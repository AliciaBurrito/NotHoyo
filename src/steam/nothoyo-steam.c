// Reads and edits Steam's shortcuts.vdf, the tool mapping in config.vdf and the overlay setting in
// localconfig.vdf. Steam rewrites them when it quits, so edits only happen while it's closed.

#include <ctype.h>
#include <errno.h>
#include <limits.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <strings.h>

#include "hypstore.h"

enum { T_MAP = 0, T_STR = 1, T_INT = 2, T_FLOAT = 3, T_PTR = 4, T_U64 = 7, T_END = 8, T_I64 = 10 };

typedef struct { unsigned char *p; size_t len, cap; } buf_t;

static int fail(const char *msg) {
    fprintf(stderr, "nothoyo-steam: %s\n", msg);
    return 1;
}

// Reads the whole file, or returns 0. A read that fails partway counts as a failure, so half a file is never
// edited and written back. errno is ENOENT when the file isn't there at all.
static int read_file(const char *path, buf_t *b) {
    FILE *f = fopen(path, "rb");
    if (!f) return 0;
    b->len = 0;
    for (;;) {
        if (b->len + 4096 > b->cap) {
            b->cap = b->cap ? b->cap * 2 : 65536;
            b->p = realloc(b->p, b->cap);
            if (!b->p) { fclose(f); errno = ENOMEM; return 0; }
        }
        size_t n = fread(b->p + b->len, 1, 4096, f);
        b->len += n;
        if (n < 4096) break;
    }
    int ok = !ferror(f);
    fclose(f);
    if (!ok) errno = EIO;
    return ok;
}

// Writes next to the file and renames over it, so a failure never leaves half a file.
static int write_file(const char *path, const void *data, size_t len) {
    char tmp[4096];
    snprintf(tmp, sizeof tmp, "%s.nothoyo-tmp", path);
    FILE *f = fopen(tmp, "wb");
    if (!f) return 0;
    int ok = fwrite(data, 1, len, f) == len;
    ok = fclose(f) == 0 && ok;
    if (!ok || rename(tmp, path) != 0) { remove(tmp); return 0; }
    return 1;
}

static void put(buf_t *b, const void *data, size_t n) {
    if (!n) return;
    if (b->len + n > b->cap) {
        b->cap = (b->len + n) * 2;
        b->p = realloc(b->p, b->cap);
        if (!b->p) exit(fail("out of memory"));
    }
    memcpy(b->p + b->len, data, n);
    b->len += n;
}

static void put_str(buf_t *b, const char *key, const char *value) {
    put(b, &(unsigned char){T_STR}, 1);
    put(b, key, strlen(key) + 1);
    put(b, value, strlen(value) + 1);
}

static void put_int(buf_t *b, const char *key, uint32_t value) {
    unsigned char le[4] = { value, value >> 8, value >> 16, value >> 24 };
    put(b, &(unsigned char){T_INT}, 1);
    put(b, key, strlen(key) + 1);
    put(b, le, 4);
}

// Any unique id will do: Steam keeps the appid it's given and names the prefix and artwork
// after it.
static uint32_t shortcut_id(const char *exe, const char *name) {
    uint32_t crc = 0xffffffff;
    for (int part = 0; part < 2; part++)
        for (const unsigned char *s = (const unsigned char *)(part ? name : exe); *s; s++) {
            crc ^= *s;
            for (int k = 0; k < 8; k++) crc = crc >> 1 ^ (0xedb88320 & -(crc & 1));
        }
    return ~crc | 0x80000000;
}

// Skips one map's contents up to and including its end byte. 0 if it doesn't parse.
static size_t skip_map(const buf_t *b, size_t at) {
    while (at < b->len) {
        unsigned char type = b->p[at++];
        if (type == T_END) return at;
        const void *nul = memchr(b->p + at, 0, b->len - at);
        if (!nul) return 0;
        at = (size_t)((const unsigned char *)nul - b->p) + 1;
        switch (type) {
        case T_MAP: if (!(at = skip_map(b, at))) return 0; break;
        case T_STR:
            if (!(nul = memchr(b->p + at, 0, b->len - at))) return 0;
            at = (size_t)((const unsigned char *)nul - b->p) + 1;
            break;
        case T_INT: case T_FLOAT: case T_PTR: at += 4; break;
        case T_U64: case T_I64: at += 8; break;
        default: return 0;
        }
    }
    return 0;
}

// The shortcuts map: where its entries start and where its end byte sits.
static int shortcuts_map(const buf_t *b, size_t *first, size_t *end) {
    static const char head[] = "\0shortcuts";
    if (b->len < sizeof head + 2 || memcmp(b->p, head, sizeof head) != 0) return 0;
    *first = sizeof head;
    size_t after = skip_map(b, *first);
    if (!after || after + 1 != b->len || b->p[after] != T_END) return 0;
    *end = after - 1;
    return 1;
}

typedef struct { const char *name, *exe, *options; uint32_t appid; size_t body, stop; } entry_t;

// One entry starting at its map byte: the fields this cares about, where its contents start
// and where the next entry starts. 0 if it doesn't parse.
static int read_entry(const buf_t *b, size_t at, entry_t *e) {
    if (b->p[at++] != T_MAP) return 0;
    at += strlen((const char *)b->p + at) + 1;
    size_t stop = skip_map(b, at);
    if (!stop) return 0;
    *e = (entry_t){ "", "", "", 0, at, stop };
    while (at < stop - 1) {
        unsigned char type = b->p[at++];
        const char *key = (const char *)b->p + at;
        at += strlen(key) + 1;
        if (type == T_STR) {
            if (!strcasecmp(key, "AppName")) e->name = (const char *)b->p + at;
            if (!strcasecmp(key, "Exe")) e->exe = (const char *)b->p + at;
            if (!strcasecmp(key, "LaunchOptions")) e->options = (const char *)b->p + at;
            at += strlen((const char *)b->p + at) + 1;
        } else if (type == T_INT) {
            if (!strcasecmp(key, "appid"))
                e->appid = b->p[at] | b->p[at + 1] << 8 | b->p[at + 2] << 16 | (uint32_t)b->p[at + 3] << 24;
            at += 4;
        } else if (type == T_MAP) {
            at = skip_map(b, at);
        } else {
            at += type == T_U64 || type == T_I64 ? 8 : 4;
        }
    }
    return 1;
}

// Calls fn with each shortcut's name, exe and appid. Returns how many there are, -1 if the
// file's not one this reads.
static int each_shortcut(const buf_t *b, int (*fn)(const char *, const char *, uint32_t, void *),
                         void *ctx) {
    size_t at, end;
    if (!shortcuts_map(b, &at, &end)) return -1;
    int count = 0;
    entry_t e;
    for (; at < end; at = e.stop) {
        if (!read_entry(b, at, &e)) return -1;
        count++;
        if (fn && fn(e.name, e.exe, e.appid, ctx)) break;
    }
    return count;
}

static int match_name(const char *name, const char *exe, uint32_t appid, void *ctx) {
    (void)exe;
    const char **want = ctx;
    if (strcasecmp(name, want[0]) != 0) return 0;
    printf("%u\n", appid);
    want[1] = "found";
    return 1;
}

static int find_shortcut(const char *vdf, const char *name) {
    buf_t b = {0};
    if (!read_file(vdf, &b)) return 1;
    const char *want[2] = { name, NULL };
    if (each_shortcut(&b, match_name, want) < 0) return fail("shortcuts.vdf isn't in a format this reads");
    return want[1] ? 0 : 1;
}

// Steam keeps the exe in quotes.
static void unquoted(const char *exe, char *out, size_t len) {
    size_t n = strlen(exe);
    if (n >= 2 && exe[0] == '"' && exe[n - 1] == '"') snprintf(out, len, "%.*s", (int)n - 2, exe + 1);
    else snprintf(out, len, "%s", exe);
}

// Whether two paths are the same file on disk, however they're spelled.
static int match_exe(const char *name, const char *exe, uint32_t appid, void *ctx) {
    (void)name;
    const char **want = ctx;
    char path[PATH_MAX], real[PATH_MAX];
    unquoted(exe, path, sizeof path);
    if (!realpath(path, real) || strcmp(real, want[0]) != 0) return 0;
    // Steam's id for a shortcut: the appid on top, then its type.
    printf("%llu\n", (unsigned long long)appid << 32 | 0x02000000);
    want[1] = "found";
    return 1;
}

static int game_id(const char *vdf, const char *exe) {
    char real[PATH_MAX];
    buf_t b = {0};
    // Each failure says why, as the sync log keeps it for bug reports.
    if (!realpath(exe, real)) return fail("the game's file isn't there");
    if (!read_file(vdf, &b)) return fail("couldn't read shortcuts.vdf");
    const char *want[2] = { real, NULL };
    if (each_shortcut(&b, match_exe, want) < 0) return fail("shortcuts.vdf isn't in a format this reads");
    return want[1] ? 0 : fail("no shortcut runs this game");
}

// Tabs and line breaks in launch options would break the columns, so they print as spaces.
static int list_shortcuts(const char *vdf) {
    buf_t b = {0};
    size_t at, end;
    if (!read_file(vdf, &b)) return 1;
    if (!shortcuts_map(&b, &at, &end)) return fail("shortcuts.vdf isn't in a format this reads");
    entry_t e;
    for (; at < end; at = e.stop) {
        if (!read_entry(&b, at, &e)) return fail("shortcuts.vdf isn't in a format this reads");
        char path[PATH_MAX];
        unquoted(e.exe, path, sizeof path);
        printf("%u\t%s\t", e.appid, path);
        for (const char *o = e.options; *o; o++) putchar(*o == '\t' || *o == '\n' || *o == '\r' ? ' ' : *o);
        putchar('\n');
    }
    return 0;
}

// Copies every entry but appid's, numbering them again from 0 as Steam does.
static int remove_shortcut(const char *vdf, const char *appid_s) {
    uint32_t appid = (uint32_t)strtoul(appid_s, NULL, 10);
    buf_t b = {0};
    size_t at, end;
    if (!read_file(vdf, &b)) return fail("couldn't read shortcuts.vdf");
    if (!shortcuts_map(&b, &at, &end)) return fail("shortcuts.vdf isn't in a format this reads");

    buf_t out = {0};
    put(&out, b.p, at);
    int index = 0, found = 0;
    entry_t e;
    for (; at < end; at = e.stop) {
        if (!read_entry(&b, at, &e)) return fail("shortcuts.vdf isn't in a format this reads");
        if (e.appid == appid) {
            found = 1;
            continue;
        }
        char num[16];
        snprintf(num, sizeof num, "%d", index++);
        put(&out, &(unsigned char){T_MAP}, 1);
        put(&out, num, strlen(num) + 1);
        put(&out, b.p + e.body, e.stop - e.body);
    }
    put(&out, b.p + end, b.len - end);
    if (!found) return 1;
    if (!write_file(vdf, out.p, out.len)) return fail("couldn't write shortcuts.vdf");
    return 0;
}

// Rewrites one text field of appid's shortcut, keeping its other fields and every other entry.
static int set_shortcut(const char *vdf, const char *appid_s, const char *field, const char *value) {
    uint32_t appid = (uint32_t)strtoul(appid_s, NULL, 10);
    buf_t b = {0};
    size_t at, end;
    if (!read_file(vdf, &b)) return fail("couldn't read shortcuts.vdf");
    if (!shortcuts_map(&b, &at, &end)) return fail("shortcuts.vdf isn't in a format this reads");

    buf_t out = {0};
    put(&out, b.p, at);
    int found = 0;
    entry_t e;
    for (; at < end; at = e.stop) {
        if (!read_entry(&b, at, &e)) return fail("shortcuts.vdf isn't in a format this reads");
        if (e.appid != appid) {
            put(&out, b.p + at, e.stop - at);
            continue;
        }
        found = 1;
        put(&out, b.p + at, e.body - at);
        int done = 0;
        for (size_t pos = e.body; pos < e.stop - 1;) {
            unsigned char type = b.p[pos];
            const char *key = (const char *)b.p + pos + 1;
            size_t v = pos + 1 + strlen(key) + 1, next;
            if (type == T_STR) next = v + strlen((const char *)b.p + v) + 1;
            else if (type == T_MAP) next = skip_map(&b, v);
            else next = v + (type == T_U64 || type == T_I64 ? 8 : 4);
            if (!next || next > e.stop) return fail("shortcuts.vdf isn't in a format this reads");
            if (type == T_STR && !strcasecmp(key, field)) {
                put_str(&out, key, value);
                done = 1;
            } else {
                put(&out, b.p + pos, next - pos);
            }
            pos = next;
        }
        if (!done) put_str(&out, field, value);
        put(&out, &(unsigned char){T_END}, 1);
    }
    put(&out, b.p + end, b.len - end);
    if (!found) return 1;
    if (!write_file(vdf, out.p, out.len)) return fail("couldn't write shortcuts.vdf");
    return 0;
}

static int add_shortcut(char **a) {
    const char *vdf = a[0], *name = a[2], *exe = a[3], *dir = a[4], *options = a[5];
    uint32_t appid = (uint32_t)strtoul(a[1], NULL, 10);
    buf_t b = {0};
    if (!read_file(vdf, &b)) {
        // Only a file that isn't there starts empty. One that can't be read would lose every shortcut.
        if (errno != ENOENT) return fail("couldn't read shortcuts.vdf");
        static const unsigned char empty[] = "\0shortcuts\0\x08\x08";
        put(&b, empty, sizeof empty - 1);
    }
    int count = each_shortcut(&b, NULL, NULL);
    if (count < 0) return fail("shortcuts.vdf isn't in a format this reads");

    char index[16], quoted_exe[4096], quoted_dir[4096];
    snprintf(index, sizeof index, "%d", count);
    snprintf(quoted_exe, sizeof quoted_exe, "\"%s\"", exe);
    snprintf(quoted_dir, sizeof quoted_dir, "\"%s\"", dir);

    buf_t e = {0};
    put(&e, &(unsigned char){T_MAP}, 1);
    put(&e, index, strlen(index) + 1);
    put_int(&e, "appid", appid);
    put_str(&e, "AppName", name);
    put_str(&e, "Exe", quoted_exe);
    put_str(&e, "StartDir", quoted_dir);
    put_str(&e, "icon", "");
    put_str(&e, "ShortcutPath", "");
    put_str(&e, "LaunchOptions", options);
    put_int(&e, "IsHidden", 0);
    put_int(&e, "AllowDesktopConfig", 1);
    put_int(&e, "AllowOverlay", 1);
    put_int(&e, "OpenVR", 0);
    put_int(&e, "Devkit", 0);
    put_str(&e, "DevkitGameID", "");
    put_int(&e, "DevkitOverrideAppID", 0);
    put_int(&e, "LastPlayTime", 0);
    put_str(&e, "FlatpakAppID", "");
    put_str(&e, "sortas", "");
    put(&e, &(unsigned char){T_MAP}, 1);
    put(&e, "tags", 5);
    put(&e, &(unsigned char){T_END}, 1);
    put(&e, &(unsigned char){T_END}, 1);

    size_t first, end;
    shortcuts_map(&b, &first, &end);
    buf_t out = {0};
    put(&out, b.p, end);
    put(&out, e.p, e.len);
    put(&out, b.p + end, b.len - end);
    if (!write_file(vdf, out.p, out.len)) return fail("couldn't write shortcuts.vdf");
    return 0;
}

// config.vdf as text, split into lines.
typedef struct { char **line; int count; } lines_t;

static int read_lines(const char *path, lines_t *l) {
    buf_t b = {0};
    if (!read_file(path, &b)) return 0;
    put(&b, "", 1);
    l->count = 0;
    l->line = NULL;
    for (char *s = (char *)b.p, *nl; *s; s = nl + 1) {
        nl = strchr(s, '\n');
        l->line = realloc(l->line, sizeof *l->line * (size_t)(l->count + 1));
        l->line[l->count++] = s;
        if (!nl) break;
        *nl = 0;
        if (!nl[1]) break;
    }
    return 1;
}

static const char *trimmed(const char *s) {
    while (isspace((unsigned char)*s)) s++;
    return s;
}

static int is_line(const lines_t *l, int i, const char *s) {
    return i >= 0 && i < l->count && !strcmp(trimmed(l->line[i]), s);
}

// Whether line i is "key", its quotes included. Steam's keys ignore case.
static int is_key(const lines_t *l, int i, const char *key) {
    const char *t = trimmed(l->line[i]);
    size_t n = strlen(key);
    return t[0] == '"' && !strncasecmp(t + 1, key, n) && t[n + 1] == '"' && !t[n + 2];
}

// The line with the "}" that closes the block opened on line open, or -1.
static int block_end(const lines_t *l, int open) {
    for (int i = open + 1, depth = 1; i < l->count; i++) {
        if (is_line(l, i, "{")) depth++;
        else if (is_line(l, i, "}") && --depth == 0) return i;
    }
    return -1;
}

// The "{" line of key's block, directly inside the block opened on line open, or -1.
static int child_block(const lines_t *l, int open, const char *key) {
    for (int i = open + 1, depth = 1; i < l->count; i++) {
        if (is_line(l, i, "{")) depth++;
        else if (is_line(l, i, "}") && --depth == 0) return -1;
        else if (depth == 1 && is_key(l, i, key) && is_line(l, i + 1, "{")) return i + 1;
    }
    return -1;
}

// The line of key's value directly inside the block opened on line open, or -1.
static int child_value(const lines_t *l, int open, const char *key) {
    size_t n = strlen(key);
    for (int i = open + 1, depth = 1; i < l->count; i++) {
        const char *t = trimmed(l->line[i]);
        if (!strcmp(t, "{")) depth++;
        else if (!strcmp(t, "}") && --depth == 0) return -1;
        else if (depth == 1 && t[0] == '"' && !strncasecmp(t + 1, key, n) && t[n + 1] == '"' && t[n + 2]) return i;
    }
    return -1;
}

static int root_open(const lines_t *l) {
    for (int i = 0; i < l->count; i++)
        if (is_line(l, i, "{")) return i;
    return -1;
}

// Line i's indent: everything before its first stop character, up to 60 of them.
static void indent_of(const lines_t *l, int i, char stop, char *out, size_t size) {
    size_t n = strcspn(l->line[i], (char[]){ stop, 0 });
    snprintf(out, size, "%.*s", (int)(n < 60 ? n : 60), l->line[i]);
}

static void put_line(buf_t *b, const char *indent, int tabs, const char *s) {
    put(b, indent, strlen(indent));
    for (int i = 0; i < tabs; i++) put(b, "\t", 1);
    put(b, s, strlen(s));
    put(b, "\n", 1);
}

static void put_pair(buf_t *b, const char *indent, int tabs, const char *key, const char *value) {
    char line[512];
    snprintf(line, sizeof line, "\"%s\"\t\t\"%s\"", key, value);
    put_line(b, indent, tabs, line);
}

static void put_lines(buf_t *b, const lines_t *l, int from, int to) {
    for (int i = from; i < to; i++) put_line(b, "", 0, l->line[i]);
}

// Steam's tool mapping: the line with CompatToolMapping's "{", wherever it is, or -1.
static int mapping_open(const lines_t *l) {
    for (int i = 0; i + 1 < l->count; i++)
        if (is_key(l, i, "CompatToolMapping") && is_line(l, i + 1, "{")) return i + 1;
    return -1;
}

// The tool the mapping gives appid, or NULL. Appid 0 is Steam's default for everything.
static const char *mapping_tool(const lines_t *l, const char *appid) {
    int entry = child_block(l, mapping_open(l), appid);
    int at = entry < 0 ? -1 : child_value(l, entry, "name");
    if (at < 0) return NULL;
    static char value[256];
    const char *s = strchr(trimmed(l->line[at]) + strlen("\"name\""), '"');
    if (!s) return NULL;
    snprintf(value, sizeof value, "%s", s + 1);
    char *q = strchr(value, '"');
    if (q) *q = 0;
    return *value ? value : NULL;
}

static int tool_of(const char *vdf, const char *appid) {
    lines_t l;
    if (!read_lines(vdf, &l)) return fail("couldn't read config.vdf");
    const char *tool = mapping_tool(&l, appid);
    if (!tool) return 1;
    printf("%s\n", tool);
    return 0;
}

static int default_tool(const char *vdf) {
    return tool_of(vdf, "0");
}

static int set_tool(const char *vdf, const char *appid, const char *tool) {
    lines_t l;
    if (!read_lines(vdf, &l)) return fail("couldn't read config.vdf");
    int open = mapping_open(&l);
    // A Steam that's never had a tool picked has no mapping yet. It goes under
    // InstallConfigStore > Software > Valve > Steam.
    int steam = -1;
    if (open < 0) {
        int root = root_open(&l);
        int software = child_block(&l, root, "Software");
        int valve = software < 0 ? -1 : child_block(&l, software, "Valve");
        steam = valve < 0 ? -1 : child_block(&l, valve, "Steam");
        if (steam < 0) return fail("config.vdf isn't in a format this reads");
    }

    // An entry left by an earlier run is dropped.
    int old = open < 0 ? -1 : child_block(&l, open, appid);
    int old_end = old < 0 ? -1 : block_end(&l, old);

    char indent[64];
    indent_of(&l, open >= 0 ? open : steam, '{', indent, sizeof indent);
    int inner = open >= 0 ? 1 : 2;
    buf_t out = {0};
    int after = open >= 0 ? open : steam;
    put_lines(&out, &l, 0, after + 1);
    if (open < 0) {
        put_line(&out, indent, 1, "\"CompatToolMapping\"");
        put_line(&out, indent, 1, "{");
    }
    char key[64];
    snprintf(key, sizeof key, "\"%s\"", appid);
    put_line(&out, indent, inner, key);
    put_line(&out, indent, inner, "{");
    put_pair(&out, indent, inner + 1, "name", tool);
    put_pair(&out, indent, inner + 1, "config", "");
    put_pair(&out, indent, inner + 1, "priority", "250");
    put_line(&out, indent, inner, "}");
    if (open < 0) put_line(&out, indent, 1, "}");
    if (old >= 0 && old_end >= 0) {
        // The old entry's key line is the one before its "{".
        put_lines(&out, &l, after + 1, old - 1);
        put_lines(&out, &l, old_end + 1, l.count);
    } else {
        put_lines(&out, &l, after + 1, l.count);
    }
    if (!write_file(vdf, out.p, out.len)) return fail("couldn't write config.vdf");
    return 0;
}

// The shortcut's "Enable the Steam Overlay while in-game" box. Steam keeps it in localconfig.vdf
// under apps, keyed by the appid as a signed number, and ignores AllowOverlay in shortcuts.vdf.
static int set_overlay(const char *vdf, const char *appid_s, int on) {
    lines_t l;
    if (!read_lines(vdf, &l)) return fail("couldn't read localconfig.vdf");
    char appid[32], value[2] = { on ? '1' : '0', 0 };
    snprintf(appid, sizeof appid, "%d", (int32_t)(uint32_t)strtoul(appid_s, NULL, 10));

    int root = root_open(&l), root_end = root < 0 ? -1 : block_end(&l, root);
    if (root_end < 0) return fail("localconfig.vdf isn't in a format this reads");
    int apps = child_block(&l, root, "apps");
    int entry = apps < 0 ? -1 : child_block(&l, apps, appid);
    int field = entry < 0 ? -1 : child_value(&l, entry, "OverlayAppEnable");

    // The new line goes right after the "{" it's in. A missing apps block goes before the root's "}".
    char indent[64], key[40];
    snprintf(key, sizeof key, "\"%s\"", appid);
    buf_t add = {0};
    int after;
    if (apps < 0) {
        indent_of(&l, root_end, '}', indent, sizeof indent);
        put_line(&add, indent, 1, "\"apps\"");
        put_line(&add, indent, 1, "{");
        put_line(&add, indent, 2, key);
        put_line(&add, indent, 2, "{");
        put_pair(&add, indent, 3, "OverlayAppEnable", value);
        put_line(&add, indent, 2, "}");
        put_line(&add, indent, 1, "}");
        after = root_end - 1;
    } else if (entry < 0) {
        indent_of(&l, apps, '{', indent, sizeof indent);
        put_line(&add, indent, 1, key);
        put_line(&add, indent, 1, "{");
        put_pair(&add, indent, 2, "OverlayAppEnable", value);
        put_line(&add, indent, 1, "}");
        after = apps;
    } else {
        indent_of(&l, apps, '{', indent, sizeof indent);
        put_pair(&add, indent, 2, "OverlayAppEnable", value);
        after = entry;
    }

    buf_t out = {0};
    for (int i = 0; i < l.count; i++) {
        if (i != field) put_line(&out, "", 0, l.line[i]);
        if (i == after) put(&out, add.p, add.len);
    }
    if (!write_file(vdf, out.p, out.len)) return fail("couldn't write localconfig.vdf");
    return 0;
}

int main(int argc, char **argv) {
    const char *cmd = argc > 1 ? argv[1] : "";
    if (!strcmp(cmd, "shortcut-id") && argc == 4) {
        char quoted[4096];
        snprintf(quoted, sizeof quoted, "\"%s\"", argv[2]);
        printf("%u\n", shortcut_id(quoted, argv[3]));
        return 0;
    }
    if (!strcmp(cmd, "find-shortcut") && argc == 4) return find_shortcut(argv[2], argv[3]);
    if (!strcmp(cmd, "shortcuts") && argc == 3) return list_shortcuts(argv[2]);
    if (!strcmp(cmd, "game-id") && argc == 4) return game_id(argv[2], argv[3]);
    if (!strcmp(cmd, "add-shortcut") && argc == 8) return add_shortcut(argv + 2);
    if (!strcmp(cmd, "remove-shortcut") && argc == 4) return remove_shortcut(argv[2], argv[3]);
    if (!strcmp(cmd, "set-shortcut") && argc == 6) return set_shortcut(argv[2], argv[3], argv[4], argv[5]);
    if (!strcmp(cmd, "default-tool") && argc == 3) return default_tool(argv[2]);
    if (!strcmp(cmd, "tool-of") && argc == 4) return tool_of(argv[2], argv[3]);
    if (!strcmp(cmd, "set-tool") && argc == 5) return set_tool(argv[2], argv[3], argv[4]);
    if (!strcmp(cmd, "set-overlay") && argc == 5 && (!strcmp(argv[4], "on") || !strcmp(argv[4], "off")))
        return set_overlay(argv[2], argv[3], !strcmp(argv[4], "on"));
    if (!strcmp(cmd, "dx12-choice") && argc == 3) return dx12_choice(argv[2]);
    if (!strcmp(cmd, "set-dx12-choice") && argc == 4 && (!strcmp(argv[3], "on") || !strcmp(argv[3], "off")))
        return set_dx12_choice(argv[2], !strcmp(argv[3], "on"));
    fprintf(stderr, "usage: nothoyo-steam shortcut-id|find-shortcut|shortcuts|game-id|add-shortcut|remove-shortcut|set-shortcut|default-tool|tool-of|set-tool|set-overlay|dx12-choice|set-dx12-choice ...\n");
    return 2;
}
