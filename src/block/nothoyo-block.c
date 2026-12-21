// Blocks HoYoverse's analytics servers in each game's Wine processes, and Star Rail's dispatch
// servers for its first request only. It swaps out the name lookups Wine's Unix side makes.
#include "../common/blocked.h"
#include "timeout.h"

#include <dlfcn.h>
#include <fcntl.h>
#include <mach-o/dyld.h>
#include <mach-o/loader.h>
#include <netdb.h>
#include <netinet/in.h>
#include <resolv.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <strings.h>
#include <sys/mman.h>
#include <sys/stat.h>
#include <sys/time.h>
#include <time.h>
#include <unistd.h>

// How long the dispatch servers stay blocked after Star Rail first asks for one, so a request
// that looks the name up more than once is blocked whole.
#ifndef FIRST_REQUEST_MS
#define FIRST_REQUEST_MS 2000
#endif

static int listed(const char *const *hosts, const char *name) {
    size_t n = strlen(name);
    if (n && name[n - 1] == '.') n--;
    for (int i = 0; hosts[i]; i++)
        if (strlen(hosts[i]) == n && strncasecmp(hosts[i], name, n) == 0) return 1;
    return 0;
}

// Star Rail's launches log what its dispatch lookups got, kept to a few hundred launches' worth.
#define LOG_MOST (256 * 1024)
static char g_log[1024];

static void note(const char *how, const char *name, const char *what) {
    if (!g_log[0]) return;
    struct timeval tv;
    gettimeofday(&tv, NULL);
    struct tm tm;
    localtime_r(&tv.tv_sec, &tm);
    char line[512];
    size_t at = strftime(line, sizeof(line), "%Y-%m-%d %H:%M:%S", &tm);
    int n = snprintf(line + at, sizeof(line) - at, ".%03d pid %d %s %s: %s\n", (int)(tv.tv_usec / 1000),
                     (int)getpid(), how, name, what);
    if (n < 0) return;
    size_t len = at + (size_t)n < sizeof(line) ? at + (size_t)n : sizeof(line) - 1;
    int fd = open(g_log, O_WRONLY | O_APPEND | O_CREAT | O_CLOEXEC, 0644);
    if (fd < 0) return;
    struct stat st;
    if (fstat(fd, &st) == 0 && st.st_size > LOG_MOST) (void)!ftruncate(fd, 0);
    // One write per line, so lines from different threads and processes don't mix.
    (void)!write(fd, line, len);
    close(fd);
}

static long long now_ms(void) {
    struct timespec t;
    clock_gettime(CLOCK_MONOTONIC, &t);
    return (long long)t.tv_sec * 1000 + t.tv_nsec / 1000000;
}

// Whether this is still the first request. The first lookup starts the clock.
static int first_request(void) {
    static long long first;
    long long now = now_ms(), seen = 0;
    if (__atomic_compare_exchange_n(&first, &seen, now, 0, __ATOMIC_RELAXED, __ATOMIC_RELAXED)) return 1;
    return now - seen < FIRST_REQUEST_MS;
}

// Whether to answer a lookup as blocked, noting what it got.
static int blocked(const char *how, const char *name) {
    if (!name) return 0;
    if (listed(BLOCKED_HOSTS, name)) return 1;
    int dispatch = listed(FIRST_REQUEST_HOSTS, name);
#ifdef BLOCK_TEST_FIRST_HOST
    // The tests' build treats one more name like a dispatch server.
    const char *const test_first[] = { BLOCK_TEST_FIRST_HOST, 0 };
    dispatch = dispatch || listed(test_first, name);
#endif
    if (dispatch) {
        if (first_request()) {
            note(how, name, "blocked, first request");
            return 1;
        }
        note(how, name, "allowed, after the first request");
        return 0;
    }
#ifdef BLOCK_TEST_HOST
    // The tests' build adds a name only it can answer, since /etc/hosts may block the real ones,
    // and says when it answers.
    const char *const test[] = { BLOCK_TEST_HOST, 0 };
    if (listed(test, name)) {
        fprintf(stderr, "nothoyo_block: answered %s\n", name);
        return 1;
    }
#endif
    return 0;
}

static int block_getaddrinfo(const char *node, const char *service, const struct addrinfo *hints,
                             struct addrinfo **res) {
    timeout_fix(node);
    if (!blocked("getaddrinfo", node)) return getaddrinfo(node, service, hints, res);
    struct addrinfo h = hints ? *hints : (struct addrinfo){ 0 };
    int family = h.ai_family, canon = h.ai_flags & AI_CANONNAME;
    if (family != AF_UNSPEC && family != AF_INET && family != AF_INET6) return EAI_FAMILY;
    // The real lookup builds the answer from a numeric address, so freeaddrinfo takes it as usual.
    h.ai_flags = (h.ai_flags & ~AI_CANONNAME) | AI_NUMERICHOST;
    struct addrinfo *v4 = NULL, *v6 = NULL;
    int e4 = EAI_NONAME, e6 = EAI_NONAME;
    if (family != AF_INET6) {
        h.ai_family = AF_INET;
        e4 = getaddrinfo("0.0.0.0", service, &h, &v4);
    }
    if (family != AF_INET) {
        h.ai_family = AF_INET6;
        e6 = getaddrinfo("::", service, &h, &v6);
    }
    if (!v4 && !v6) return family == AF_INET6 ? e6 : e4;
    struct addrinfo *last = v4;
    while (last && last->ai_next) last = last->ai_next;
    if (last) last->ai_next = v6;
    *res = v4 ? v4 : v6;
    if (canon) {
        free((*res)->ai_canonname);
        (*res)->ai_canonname = strdup(node);
    }
    return 0;
}

static struct hostent *block_gethostbyname(const char *name) {
    if (!blocked("gethostbyname", name)) return gethostbyname(name);
    static __thread struct in_addr addr;
    static __thread char copy[256], *aliases[1], *addrs[2];
    static __thread struct hostent h;
    strlcpy(copy, name, sizeof(copy));
    addr.s_addr = htonl(INADDR_ANY);
    addrs[0] = (char *)&addr;
    h = (struct hostent){ copy, aliases, AF_INET, sizeof(addr), addrs };
    return &h;
}

// Windows' DNS API asks DNS servers directly rather than through getaddrinfo, so these get no answer.
static int block_res_query(const char *name, int class, int type, u_char *answer, int len) {
    if (!blocked("res_query", name)) return res_query(name, class, type, answer, len);
    h_errno = HOST_NOT_FOUND;
    return -1;
}

static const struct {
    const void *real, *ours;
} kSwaps[] = {
    { (const void *)getaddrinfo, (const void *)block_getaddrinfo },
    { (const void *)gethostbyname, (const void *)block_gethostbyname },
    { (const void *)res_query, (const void *)block_res_query },
};

static const struct mach_header *g_self;

// Writes a pointer into a read-only page, putting the page back as it was unless it's __DATA.
static void store(const void **slot, const void *value, int readonly) {
    long page = getpagesize();
    void *start = (void *)((uintptr_t)slot & ~(uintptr_t)(page - 1));
    if (mprotect(start, (size_t)page, PROT_READ | PROT_WRITE) != 0) return;
    *slot = value;
    if (readonly) mprotect(start, (size_t)page, PROT_READ);
}

// dyld only honours interposing for libraries inserted at launch, and FEX's Wine loads this
// one with dlopen, so each image's bound pointers are swapped instead.
static void swap_image(const struct mach_header *header, intptr_t slide) {
    // Never this library, whose own calls reach the real lookups, nor macOS's shared cache.
    if (header == g_self || header->magic != MH_MAGIC_64 || (header->flags & MH_DYLIB_IN_CACHE)) return;
    const struct load_command *cmd = (const void *)((const struct mach_header_64 *)header + 1);
    for (uint32_t i = 0; i < header->ncmds; i++, cmd = (const void *)((const char *)cmd + cmd->cmdsize)) {
        if (cmd->cmd != LC_SEGMENT_64) continue;
        const struct segment_command_64 *seg = (const void *)cmd;
        const struct section_64 *sect = (const void *)(seg + 1);
        int readonly = strcmp(seg->segname, "__DATA") != 0;
        for (uint32_t j = 0; j < seg->nsects; j++, sect++) {
            uint32_t type = sect->flags & SECTION_TYPE;
            if (type != S_NON_LAZY_SYMBOL_POINTERS && type != S_LAZY_SYMBOL_POINTERS) continue;
            const void **slots = (const void **)(sect->addr + slide);
            for (uint64_t k = 0; k < sect->size / sizeof(*slots); k++)
                for (size_t s = 0; s < sizeof(kSwaps) / sizeof(kSwaps[0]); s++)
                    if (slots[k] == kSwaps[s].real) store(&slots[k], kSwaps[s].ours, readonly);
        }
    }
}

// dyld calls swap_image for every image already loaded, then for each one loaded later.
__attribute__((constructor)) static void block_load(void) {
    const char *log = getenv("NOTHOYO_BLOCK_LOG"), *home = getenv("HOME");
    const char *starrail = getenv("NOTPROTON_NOTHOYO_STARRAIL");
    if (log && *log) {
        strlcpy(g_log, log, sizeof(g_log));
    } else if (starrail && strcmp(starrail, "1") == 0 && home && *home) {
        char dir[1024];
        snprintf(dir, sizeof(dir), "%s/Library/Logs/NotHoyo", home);
        mkdir(dir, 0755);
        snprintf(g_log, sizeof(g_log), "%s/nothoyo-block.log", dir);
    }
    Dl_info info;
    if (!dladdr((const void *)block_load, &info)) return;
    g_self = info.dli_fbase;
    _dyld_register_func_for_add_image(swap_image);
}
