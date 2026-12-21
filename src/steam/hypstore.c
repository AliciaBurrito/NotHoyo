// ZZZ's Launch with DX12 tick, from the LevelDB folder behind HoYoPlay's web storage. A write appends
// one record to the log, so it only happens while HoYoPlay is closed and the log reads cleanly.

#include <dirent.h>
#include <fcntl.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/stat.h>
#include <unistd.h>

#include "hypstore.h"

#define LOG_BLOCK 32768
#define ITEM "gameDXLaunchConfigByBiz"
#define MAX_FILES 256

typedef struct { uint8_t *p; size_t len; } bytes_t;

typedef struct {
    uint64_t last_seq, log_number, prev_log;
    uint64_t live[MAX_FILES];
    int live_count;
    // The newest value of the item, and the newest sequence number anywhere.
    uint64_t best_seq, max_seq;
    int found, deleted;
    bytes_t key, value;
} db_t;

static int slurp(const char *path, bytes_t *b) {
    FILE *f = fopen(path, "rb");
    if (!f) return 0;
    struct stat st;
    if (fstat(fileno(f), &st) != 0 || st.st_size < 0) { fclose(f); return 0; }
    b->len = (size_t)st.st_size;
    b->p = malloc(b->len + 1);
    int ok = b->p && fread(b->p, 1, b->len, f) == b->len;
    fclose(f);
    return ok;
}

static int varint(const uint8_t *p, size_t len, size_t *i, uint64_t *out) {
    uint64_t r = 0;
    for (int shift = 0; shift < 64 && *i < len; shift += 7) {
        uint8_t c = p[(*i)++];
        r |= (uint64_t)(c & 0x7f) << shift;
        if (c < 0x80) { *out = r; return 1; }
    }
    return 0;
}

static int slice(const uint8_t *p, size_t len, size_t *i, const uint8_t **s, size_t *n) {
    uint64_t l;
    if (!varint(p, len, i, &l) || l > len - *i) return 0;
    *s = p + *i;
    *n = (size_t)l;
    *i += (size_t)l;
    return 1;
}

static uint32_t crc_table[256];

static uint32_t crc32c(uint32_t crc, const uint8_t *p, size_t n) {
    if (!crc_table[1])
        for (uint32_t i = 0; i < 256; i++) {
            uint32_t c = i;
            for (int k = 0; k < 8; k++) c = c & 1 ? (c >> 1) ^ 0x82f63b78 : c >> 1;
            crc_table[i] = c;
        }
    crc = ~crc;
    while (n--) crc = crc_table[(crc ^ *p++) & 0xff] ^ (crc >> 8);
    return ~crc;
}

static uint32_t masked_crc(const uint8_t *p, size_t n) {
    uint32_t c = crc32c(0, p, n);
    return ((c >> 15) | (c << 17)) + 0xa282ead8;
}

static uint32_t le32(const uint8_t *p) { return p[0] | p[1] << 8 | p[2] << 16 | (uint32_t)p[3] << 24; }

static uint64_t le64(const uint8_t *p) { return le32(p) | (uint64_t)le32(p + 4) << 32; }

static int is_item(const uint8_t *k, size_t n) {
    static const char tail[] = "\0\1" ITEM;
    size_t t = sizeof tail - 1;
    return n > t && k[0] == '_' && !memcmp(k + n - t, tail, t);
}

static void seen(db_t *db, const uint8_t *k, size_t kn, uint64_t seq, int type, const uint8_t *v, size_t vn) {
    if (seq > db->max_seq) db->max_seq = seq;
    if (!is_item(k, kn) || (db->found && seq <= db->best_seq)) return;
    uint8_t *kc = malloc(kn), *vc = malloc(vn ? vn : 1);
    if (!kc || !vc) { free(kc); free(vc); return; }
    memcpy(kc, k, kn);
    if (vn) memcpy(vc, v, vn);
    free(db->key.p);
    free(db->value.p);
    db->found = 1;
    db->best_seq = seq;
    db->deleted = type == 0;
    db->key = (bytes_t){ kc, kn };
    db->value = (bytes_t){ vc, vn };
}

// --- tables -------------------------------------------------------------------------------

static int snappy(const uint8_t *in, size_t n, bytes_t *out) {
    size_t i = 0;
    uint64_t size;
    if (!varint(in, n, &i, &size) || size > (64u << 20)) return 0;
    uint8_t *o = malloc(size ? size : 1);
    if (!o) return 0;
    size_t w = 0;
    while (i < n) {
        uint8_t tag = in[i++];
        size_t len, off = 0;
        if ((tag & 3) == 0) {
            len = tag >> 2;
            if (len >= 60) {
                size_t nb = len - 59;
                if (n - i < nb) goto bad;
                len = 0;
                for (size_t k = 0; k < nb; k++) len |= (size_t)in[i + k] << (8 * k);
                i += nb;
            }
            len++;
            if (n - i < len || size - w < len) goto bad;
            memcpy(o + w, in + i, len);
            i += len;
            w += len;
            continue;
        }
        if ((tag & 3) == 1) {
            if (i >= n) goto bad;
            len = ((tag >> 2) & 7) + 4;
            off = (size_t)(tag >> 5) << 8 | in[i++];
        } else {
            size_t nb = (tag & 3) == 2 ? 2 : 4;
            if (n - i < nb) goto bad;
            len = (tag >> 2) + 1;
            for (size_t k = 0; k < nb; k++) off |= (size_t)in[i + k] << (8 * k);
            i += nb;
        }
        if (!off || off > w || size - w < len) goto bad;
        for (size_t k = 0; k < len; k++, w++) o[w] = o[w - off];
    }
    if (w != size) goto bad;
    *out = (bytes_t){ o, w };
    return 1;
bad:
    free(o);
    return 0;
}

static int block(const bytes_t *f, uint64_t off, uint64_t size, bytes_t *out) {
    // Written so a huge size from a damaged file can't wrap around.
    if (off > f->len || f->len - off < 5 || size > f->len - off - 5) return 0;
    const uint8_t *d = f->p + off;
    if (d[size] == 1) return snappy(d, (size_t)size, out);
    if (d[size] != 0) return 0;
    *out = (bytes_t){ (uint8_t *)d, (size_t)size };
    return 1;
}

typedef int (*entry_fn)(void *ctx, const uint8_t *k, size_t kn, const uint8_t *v, size_t vn);

static int entries(const bytes_t *b, entry_fn fn, void *ctx) {
    if (b->len < 4) return 0;
    uint32_t restarts = le32(b->p + b->len - 4);
    if (restarts > (b->len - 4) / 4) return 0;
    size_t end = b->len - 4 - 4 * (size_t)restarts, i = 0;
    uint8_t *key = NULL;
    size_t key_len = 0;
    int ok = 1;
    while (ok && i < end) {
        uint64_t shared, unshared, vlen;
        if (!varint(b->p, end, &i, &shared) || !varint(b->p, end, &i, &unshared) || !varint(b->p, end, &i, &vlen)
            || shared > key_len || unshared > end - i || vlen > end - i - unshared) { ok = 0; break; }
        uint8_t *k = realloc(key, shared + unshared + 1);
        if (!k) { ok = 0; break; }
        key = k;
        memcpy(key + shared, b->p + i, unshared);
        key_len = shared + unshared;
        i += unshared;
        ok = fn(ctx, key, key_len, b->p + i, vlen);
        i += vlen;
    }
    free(key);
    return ok;
}

typedef struct { db_t *db; const bytes_t *file; } table_ctx;

static int data_entry(void *ctx, const uint8_t *k, size_t kn, const uint8_t *v, size_t vn) {
    db_t *db = ((table_ctx *)ctx)->db;
    if (kn < 8) return 0;
    uint64_t tag = le64(k + kn - 8);
    seen(db, k, kn - 8, tag >> 8, (int)(tag & 0xff), v, vn);
    return 1;
}

static int index_entry(void *ctx, const uint8_t *k, size_t kn, const uint8_t *v, size_t vn) {
    (void)k; (void)kn;
    table_ctx *t = ctx;
    size_t i = 0;
    uint64_t off, size;
    bytes_t b;
    if (!varint(v, vn, &i, &off) || !varint(v, vn, &i, &size) || !block(t->file, off, size, &b)) return 0;
    int ok = entries(&b, data_entry, ctx);
    if (b.p < t->file->p || b.p >= t->file->p + t->file->len) free(b.p);
    return ok;
}

static int read_table(db_t *db, const char *path) {
    bytes_t f;
    if (!slurp(path, &f)) return 0;
    int ok = 0;
    if (f.len >= 48 && le64(f.p + f.len - 8) == 0xdb4775248b80fb57ull) {
        const uint8_t *foot = f.p + f.len - 48;
        size_t i = 0;
        uint64_t moff, msize, ioff, isize;
        bytes_t idx;
        table_ctx t = { db, &f };
        if (varint(foot, 40, &i, &moff) && varint(foot, 40, &i, &msize) && varint(foot, 40, &i, &ioff)
            && varint(foot, 40, &i, &isize) && block(&f, ioff, isize, &idx)) {
            ok = entries(&idx, index_entry, &t);
            if (idx.p < f.p || idx.p >= f.p + f.len) free(idx.p);
        }
    }
    free(f.p);
    return ok;
}

// --- logs ---------------------------------------------------------------------------------

typedef int (*record_fn)(void *ctx, const uint8_t *p, size_t n);

// Every record in a LevelDB log file. Fails on anything torn or damaged, unless it's only the
// last record cut short, which LevelDB drops too. *clean says whether that happened.
static int records(const bytes_t *f, record_fn fn, void *ctx, int *clean) {
    uint8_t *rec = NULL;
    size_t rec_len = 0, i = 0;
    int in_frag = 0, ok = 1;
    *clean = 1;
    while (ok && i < f->len) {
        size_t left = LOG_BLOCK - i % LOG_BLOCK;
        if (left < 7) {
            if (f->len - i < left) { *clean = 0; break; }
            i += left;
            continue;
        }
        if (f->len - i < 7) { *clean = 0; break; }
        const uint8_t *h = f->p + i;
        size_t n = h[4] | h[5] << 8;
        uint8_t type = h[6];
        if (type == 0 && n == 0) {
            // Zero padding to the end of the block.
            i += left;
            continue;
        }
        if (n + 7 > left) { ok = 0; break; }
        if (f->len - i < n + 7) { *clean = 0; break; }
        if (masked_crc(h + 6, n + 1) != le32(h)) { ok = 0; break; }
        const uint8_t *d = h + 7;
        i += n + 7;
        if (type == 1 || type == 2) {
            if (in_frag) { ok = 0; break; }
            rec_len = 0;
        } else if ((type == 3 || type == 4) && !in_frag) {
            ok = 0;
            break;
        } else if (type < 1 || type > 4) {
            ok = 0;
            break;
        }
        uint8_t *r = realloc(rec, rec_len + n + 1);
        if (!r) { ok = 0; break; }
        rec = r;
        memcpy(rec + rec_len, d, n);
        rec_len += n;
        in_frag = type == 2 || type == 3;
        if (type == 1 || type == 4) ok = fn(ctx, rec, rec_len);
    }
    if (ok && in_frag) *clean = 0;
    free(rec);
    return ok;
}

static int batch(void *ctx, const uint8_t *p, size_t n) {
    db_t *db = ctx;
    if (n < 12) return 0;
    uint64_t seq = le64(p);
    uint32_t count = le32(p + 8);
    size_t i = 12;
    for (uint32_t c = 0; c < count; c++, seq++) {
        if (i >= n) return 0;
        uint8_t tag = p[i++];
        const uint8_t *k, *v = NULL;
        size_t kn, vn = 0;
        if (!slice(p, n, &i, &k, &kn)) return 0;
        if (tag == 1) {
            if (!slice(p, n, &i, &v, &vn)) return 0;
        } else if (tag != 0) {
            return 0;
        }
        seen(db, k, kn, seq, tag, v, vn);
    }
    return 1;
}

static int version_edit(void *ctx, const uint8_t *p, size_t n) {
    db_t *db = ctx;
    size_t i = 0;
    while (i < n) {
        uint64_t tag, a, b, c;
        const uint8_t *s;
        size_t sn;
        if (!varint(p, n, &i, &tag)) return 0;
        switch (tag) {
        case 1: if (!slice(p, n, &i, &s, &sn)) return 0; break;
        case 2: if (!varint(p, n, &i, &db->log_number)) return 0; break;
        case 3: if (!varint(p, n, &i, &a)) return 0; break;
        case 4: if (!varint(p, n, &i, &db->last_seq)) return 0; break;
        case 5: if (!varint(p, n, &i, &a) || !slice(p, n, &i, &s, &sn)) return 0; break;
        case 6:
            if (!varint(p, n, &i, &a) || !varint(p, n, &i, &b)) return 0;
            for (int k = 0; k < db->live_count; k++)
                if (db->live[k] == b) db->live[k--] = db->live[--db->live_count];
            break;
        case 7:
            if (!varint(p, n, &i, &a) || !varint(p, n, &i, &b) || !varint(p, n, &i, &c)
                || !slice(p, n, &i, &s, &sn) || !slice(p, n, &i, &s, &sn) || db->live_count == MAX_FILES)
                return 0;
            db->live[db->live_count++] = b;
            break;
        case 9: if (!varint(p, n, &i, &db->prev_log)) return 0; break;
        default: return 0;
        }
    }
    return 1;
}

// --- the folder ---------------------------------------------------------------------------

typedef struct { uint64_t number; char name[64]; } log_t;

// Reads the folder. Fills in the newest log file, which a write appends to. With strict, that
// log has to end cleanly too, as it does once HoYoPlay has closed.
static int open_db(const char *dir, db_t *db, log_t *newest, int strict) {
    memset(db, 0, sizeof *db);
    memset(newest, 0, sizeof *newest);
    char path[4096], name[256] = "";
    snprintf(path, sizeof path, "%s/CURRENT", dir);
    FILE *f = fopen(path, "r");
    if (!f) return 0;
    int got = fgets(name, sizeof name, f) != NULL;
    fclose(f);
    name[strcspn(name, "\r\n")] = 0;
    if (!got || strncmp(name, "MANIFEST-", 9) || strchr(name, '/')) return 0;

    bytes_t m;
    int clean;
    snprintf(path, sizeof path, "%s/%s", dir, name);
    if (!slurp(path, &m)) return 0;
    int ok = records(&m, version_edit, db, &clean);
    free(m.p);
    if (!ok) return 0;

    for (int k = 0; k < db->live_count; k++) {
        snprintf(path, sizeof path, "%s/%06llu.ldb", dir, (unsigned long long)db->live[k]);
        if (access(path, R_OK) != 0)
            snprintf(path, sizeof path, "%s/%06llu.sst", dir, (unsigned long long)db->live[k]);
        if (!read_table(db, path)) return 0;
    }

    DIR *d = opendir(dir);
    if (!d) return 0;
    log_t logs[MAX_FILES];
    int count = 0;
    struct dirent *e;
    while ((e = readdir(d)) && count < MAX_FILES) {
        char *end;
        unsigned long long num = strtoull(e->d_name, &end, 10);
        if (end == e->d_name || strcmp(end, ".log") || strlen(e->d_name) >= sizeof logs[0].name) continue;
        if (num < db->log_number && num != db->prev_log) continue;
        logs[count].number = num;
        strcpy(logs[count++].name, e->d_name);
    }
    closedir(d);
    if (!count) return 0;
    // Oldest first, as LevelDB replays them.
    for (int a = 0; a < count; a++)
        for (int b = a + 1; b < count; b++)
            if (logs[b].number < logs[a].number) { log_t t = logs[a]; logs[a] = logs[b]; logs[b] = t; }
    for (int k = 0; k < count; k++) {
        bytes_t l;
        snprintf(path, sizeof path, "%s/%s", dir, logs[k].name);
        if (!slurp(path, &l)) return 0;
        ok = records(&l, batch, db, &clean);
        free(l.p);
        if (!ok || (strict && k == count - 1 && !clean)) return 0;
    }
    *newest = logs[count - 1];
    if (db->last_seq > db->max_seq) db->max_seq = db->last_seq;
    return 1;
}

// --- the JSON -----------------------------------------------------------------------------
// Chromium stores the item as UTF-16 after a 0 byte, or Latin-1 after a 1. Both are read as 16-bit units.

typedef struct { uint16_t *u; size_t n; } text_t;

static int to_text(const bytes_t *v, text_t *t) {
    if (!v->len || v->p[0] > 1) return 0;
    size_t n = v->p[0] == 0 ? (v->len - 1) / 2 : v->len - 1;
    t->u = malloc((n + 1) * sizeof *t->u);
    if (!t->u) return 0;
    for (size_t i = 0; i < n; i++)
        t->u[i] = v->p[0] == 0 ? v->p[1 + 2 * i] | v->p[2 + 2 * i] << 8 : v->p[1 + i];
    t->n = n;
    return 1;
}

static int is_space(uint16_t c) { return c == ' ' || c == '\t' || c == '\n' || c == '\r'; }

static size_t skip_space(const text_t *t, size_t i) {
    while (i < t->n && is_space(t->u[i])) i++;
    return i;
}

// The index just past the string starting at i, or 0.
static size_t str_end(const text_t *t, size_t i) {
    if (i >= t->n || t->u[i] != '"') return 0;
    for (i++; i < t->n; i++) {
        if (t->u[i] == '\\') i++;
        else if (t->u[i] == '"') return i + 1;
    }
    return 0;
}

// The index just past the value starting at i, or 0.
static size_t value_end(const text_t *t, size_t i) {
    if (i >= t->n) return 0;
    if (t->u[i] == '"') return str_end(t, i);
    if (t->u[i] != '{' && t->u[i] != '[') {
        while (i < t->n && t->u[i] != ',' && t->u[i] != '}' && t->u[i] != ']') i++;
        return i;
    }
    int depth = 0;
    for (; i < t->n; i++) {
        if (t->u[i] == '"') {
            size_t e = str_end(t, i);
            if (!e) return 0;
            i = e - 1;
        } else if (t->u[i] == '{' || t->u[i] == '[') {
            depth++;
        } else if ((t->u[i] == '}' || t->u[i] == ']') && --depth == 0) {
            return i + 1;
        }
    }
    return 0;
}

static int key_is(const text_t *t, size_t i, size_t end, const char *want, int prefix) {
    size_t n = strlen(want);
    if (end - i - 2 < n || (!prefix && end - i - 2 != n)) return 0;
    for (size_t k = 0; k < n; k++)
        if (t->u[i + 1 + k] != (uint8_t)want[k]) return 0;
    return 1;
}

// Finds key `want` in the object starting at `obj`: its value's span, or the object's closing brace.
static int find_key(const text_t *t, size_t obj, const char *want, int prefix, size_t *vs, size_t *ve, size_t *brace) {
    size_t i = skip_space(t, obj);
    if (i >= t->n || t->u[i] != '{') return 0;
    i = skip_space(t, i + 1);
    while (i < t->n && t->u[i] != '}') {
        size_t kend = str_end(t, i);
        if (!kend) return 0;
        size_t v = skip_space(t, kend);
        if (v >= t->n || t->u[v] != ':') return 0;
        v = skip_space(t, v + 1);
        size_t e = value_end(t, v);
        if (!e) return 0;
        if (key_is(t, i, kend, want, prefix)) {
            *vs = v;
            *ve = e;
            return 2;
        }
        i = skip_space(t, e);
        if (i < t->n && t->u[i] == ',') i = skip_space(t, i + 1);
    }
    if (i >= t->n) return 0;
    *brace = i;
    return 1;
}

static int literal(const text_t *t, size_t s, size_t e, const char *want) {
    while (e > s && is_space(t->u[e - 1])) e--;
    size_t n = strlen(want);
    if (e - s != n) return 0;
    for (size_t k = 0; k < n; k++)
        if (t->u[s + k] != (uint8_t)want[k]) return 0;
    return 1;
}

// ZZZ's entry: nap_global, nap_cn and so on.
static int zzz_entry(const text_t *t, size_t *s, size_t *e) {
    size_t brace;
    return find_key(t, 0, "nap_", 1, s, e, &brace) == 2;
}

// 1 ticked, 0 not, -1 unknown.
static int ticked(const text_t *t) {
    size_t s, e, vs, ve, brace;
    if (!zzz_entry(t, &s, &e)) return -1;
    if (find_key(t, s, "userSelectedDX12", 0, &vs, &ve, &brace) != 2
        && find_key(t, s, "useDX12ByDefault", 0, &vs, &ve, &brace) != 2)
        return -1;
    return literal(t, vs, ve, "true") ? 1 : literal(t, vs, ve, "false") ? 0 : -1;
}

// --- commands -----------------------------------------------------------------------------

int dx12_choice(const char *dir) {
    db_t db;
    log_t newest;
    text_t t;
    if (!open_db(dir, &db, &newest, 0) || !db.found || db.deleted || !to_text(&db.value, &t)) return 1;
    int on = ticked(&t);
    if (on < 0) return 1;
    printf("%s\n", on ? "on" : "off");
    return 0;
}

static void put_varint(uint8_t *p, size_t *i, uint64_t v) {
    while (v >= 0x80) { p[(*i)++] = (uint8_t)(v | 0x80); v >>= 7; }
    p[(*i)++] = (uint8_t)v;
}

// The stored value with userSelectedDX12 turned on, adding it to ZZZ's entry at s if it's missing, in
// the value's own encoding. Returns 1 with the new value, 2 if it's already on, 0 if it can't be done.
static int edited_value(const bytes_t *old, const text_t *t, size_t s, int on, bytes_t *out) {
    const char *lit = on ? "true" : "false";
    char add[64];
    size_t vs, ve, brace, cut_from, cut_to;
    int found = find_key(t, s, "userSelectedDX12", 0, &vs, &ve, &brace);
    if (found == 2) {
        if (literal(t, vs, ve, lit)) return 2;
        snprintf(add, sizeof add, "%s", lit);
        cut_from = vs;
        cut_to = ve;
    } else if (found == 1) {
        size_t before = brace;
        while (before > s && is_space(t->u[before - 1])) before--;
        snprintf(add, sizeof add, "%s\"userSelectedDX12\":%s", t->u[before - 1] == '{' ? "" : ",", lit);
        cut_from = cut_to = brace;
    } else {
        return 0;
    }

    // The text with [cut_from, cut_to) swapped for add.
    size_t add_len = strlen(add), cut_len = cut_to - cut_from, n = t->n - cut_len + add_len;
    int wide = old->p[0] == 0;
    out->len = 1 + n * (wide ? 2 : 1);
    out->p = malloc(out->len);
    if (!out->p) return 0;
    out->p[0] = old->p[0];
    for (size_t i = 0; i < n; i++) {
        uint16_t c = i < cut_from ? t->u[i]
                   : i < cut_from + add_len ? (uint8_t)add[i - cut_from]
                   : t->u[i - add_len + cut_len];
        if (wide) { out->p[1 + 2 * i] = c & 0xff; out->p[2 + 2 * i] = c >> 8; }
        else out->p[1 + i] = (uint8_t)c;
    }
    return 1;
}

// A LevelDB write batch with one put, numbered seq: an 8-byte sequence number, a 4-byte count,
// then the put's type, key and value.
static int write_batch(const bytes_t *key, const bytes_t *value, uint64_t seq, bytes_t *out) {
    out->p = malloc(12 + 1 + 10 + key->len + 10 + value->len);
    if (!out->p) return 0;
    size_t i = 0;
    for (int k = 0; k < 8; k++) out->p[i++] = (uint8_t)(seq >> (8 * k));
    out->p[i++] = 1; out->p[i++] = 0; out->p[i++] = 0; out->p[i++] = 0;
    out->p[i++] = 1;
    put_varint(out->p, &i, key->len);
    memcpy(out->p + i, key->p, key->len);
    i += key->len;
    put_varint(out->p, &i, value->len);
    memcpy(out->p + i, value->p, value->len);
    i += value->len;
    out->len = i;
    return 1;
}

// The batch as log records at offset at. The log is 32 KB blocks of records with a 7-byte header, split
// into first, middle and last parts across blocks, and a block with under 7 bytes left is zero-filled.
static int log_records(const bytes_t *batch, size_t at, bytes_t *out) {
    out->p = malloc(batch->len + (batch->len / (LOG_BLOCK - 7) + 2) * 7 + LOG_BLOCK);
    if (!out->p) return 0;
    size_t w = 0, left = batch->len, done = 0;
    int first = 1;
    while (first || left) {
        size_t room = LOG_BLOCK - (at + w) % LOG_BLOCK;
        if (room < 7) {
            memset(out->p + w, 0, room);
            w += room;
            continue;
        }
        size_t part = left < room - 7 ? left : room - 7;
        int last = part == left;
        uint8_t type = first && last ? 1 : first ? 2 : last ? 4 : 3;
        uint8_t *h = out->p + w;
        h[4] = part & 0xff;
        h[5] = part >> 8;
        h[6] = type;
        memcpy(h + 7, batch->p + done, part);
        uint32_t crc = masked_crc(h + 6, part + 1);
        h[0] = crc & 0xff; h[1] = crc >> 8 & 0xff; h[2] = crc >> 16 & 0xff; h[3] = crc >> 24;
        w += part + 7;
        done += part;
        left -= part;
        first = 0;
    }
    out->len = w;
    return 1;
}

// Appends the records to the log after backing it up outside the folder, where LevelDB won't see it.
// If the tick then doesn't read back as on, the log is cut back to its old length.
static int append_checked(const char *dir, const char *path, size_t at, const bytes_t *records, int on) {
    char backup[4096];
    snprintf(backup, sizeof backup, "%s.nothoyo-backup.log", dir);
    bytes_t old;
    if (!slurp(path, &old)) return 1;
    FILE *bf = fopen(backup, "wb");
    int ok = bf && fwrite(old.p, 1, old.len, bf) == old.len;
    ok = bf && fclose(bf) == 0 && ok;
    if (!ok) {
        fprintf(stderr, "nothoyo-steam: couldn't back up HoYoPlay's storage, so it's left alone\n");
        return 1;
    }

    int fd = open(path, O_WRONLY | O_APPEND);
    if (fd < 0) return 1;
    ssize_t put = write(fd, records->p, records->len);
    if (put != (ssize_t)records->len) {
        if (ftruncate(fd, (off_t)at) != 0) fprintf(stderr, "nothoyo-steam: a copy of the log is at %s\n", backup);
        close(fd);
        return 1;
    }
    fsync(fd);
    close(fd);

    db_t again;
    log_t newest;
    text_t t;
    if (!open_db(dir, &again, &newest, 1) || !again.found || !to_text(&again.value, &t) || ticked(&t) != on) {
        int back = open(path, O_WRONLY);
        if (back < 0 || ftruncate(back, (off_t)at) != 0)
            fprintf(stderr, "nothoyo-steam: a copy of the log is at %s\n", backup);
        if (back >= 0) close(back);
        return 1;
    }
    return 0;
}

int set_dx12_choice(const char *dir, int on) {
    db_t db;
    log_t newest;
    text_t t;
    if (!open_db(dir, &db, &newest, 1)) {
        fprintf(stderr, "nothoyo-steam: couldn't read HoYoPlay's storage cleanly, so it's left alone\n");
        return 1;
    }
    if (!db.found || db.deleted || !to_text(&db.value, &t)) {
        fprintf(stderr, "nothoyo-steam: HoYoPlay hasn't stored its DX12 settings yet\n");
        return 1;
    }
    size_t s, e;
    if (!zzz_entry(&t, &s, &e)) {
        fprintf(stderr, "nothoyo-steam: HoYoPlay has no DX12 settings for Zenless Zone Zero\n");
        return 1;
    }

    bytes_t value, batch, records;
    int edited = edited_value(&db.value, &t, s, on, &value);
    if (edited == 2) return 0;
    if (!edited) return 1;
    // After everything already there, so it's the newest value.
    if (!write_batch(&db.key, &value, db.max_seq + 1, &batch)) return 1;

    char path[4096];
    snprintf(path, sizeof path, "%s/%s", dir, newest.name);
    struct stat st;
    if (stat(path, &st) != 0) return 1;
    size_t at = (size_t)st.st_size;
    if (!log_records(&batch, at, &records)) return 1;
    return append_checked(dir, path, at, &records, on);
}
