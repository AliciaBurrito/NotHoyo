// HoYoverse's analytics hosts, kept unreachable for every game (Star Rail crashes under the
// patcher otherwise). Wine resolves through macOS, so they get blocked in the Mac's
// /etc/hosts, in a marked block of our own.

#include <winsock2.h>
#include <ws2tcpip.h>

#include "hosts.h"
#include "log.h"
#include "paths.h"

#include <stdio.h>
#include <string.h>

// Global, then China.
static const char *const g_hosts[] = {
    "log-upload-os.hoyoverse.com",
    "sg-public-data-api.hoyoverse.com",
    "overseauspider.yuanshen.com",
    "log-upload.mihoyo.com",
    "public-data-api.mihoyo.com",
    "uspider.yuanshen.com",
};
#define HOST_COUNT (sizeof(g_hosts) / sizeof(g_hosts[0]))

#define BLOCK_PROMPT "NotHoyo needs to block a few HoYoverse analytics servers so its games can run safely."

// 0.0.0.0, ::, loopback, or IPv4 0.0.0.0 mapped into IPv6.
static BOOL is_nowhere(const struct sockaddr *a) {
    if (a->sa_family == AF_INET) {
        ULONG ip = ntohl(((const struct sockaddr_in *)a)->sin_addr.s_addr);
        return ip == 0 || (ip >> 24) == 127;
    }
    if (a->sa_family == AF_INET6) {
        const UCHAR *b = ((const struct sockaddr_in6 *)a)->sin6_addr.s6_addr;
        for (int i = 0; i < 15; i++)
            if (b[i] && !(i >= 10 && i <= 11 && b[i] == 0xff)) return FALSE;
        return b[15] <= 1;
    }
    return FALSE;
}

static BOOL resolves_nowhere(const char *host, int family) {
    struct addrinfo hints = { .ai_family = family, .ai_socktype = SOCK_STREAM }, *found = NULL;
    if (getaddrinfo(host, "443", &hints, &found) != 0) return TRUE;

    BOOL nowhere = TRUE;
    for (struct addrinfo *a = found; a && nowhere; a = a->ai_next) {
        if (is_nowhere(a->ai_addr)) continue;
        char ip[INET6_ADDRSTRLEN] = "?";
        const void *raw = a->ai_family == AF_INET
            ? (const void *)&((struct sockaddr_in *)a->ai_addr)->sin_addr
            : (const void *)&((struct sockaddr_in6 *)a->ai_addr)->sin6_addr;
        inet_ntop(a->ai_family, raw, ip, sizeof(ip));
        log_msg("%hs still resolves to %hs", host, ip);
        nowhere = FALSE;
    }
    freeaddrinfo(found);
    return nowhere;
}

// Whether /etc/hosts sends every host nowhere over both IPv4 and IPv6. A lookup alone can't
// tell on a network without IPv6.
static BOOL hosts_file_blocks_all(void) {
    wchar_t path[MAX_PATH];
    if (!path_to_dos(L"/etc/hosts", path, MAX_PATH)) return FALSE;
    FILE *f = _wfopen(path, L"r");
    if (!f) {
        log_msg("couldn't read /etc/hosts");
        return FALSE;
    }

    BOOL v4[HOST_COUNT] = { 0 }, v6[HOST_COUNT] = { 0 };
    char line[1024];
    while (fgets(line, sizeof(line), f)) {
        char *hash = strchr(line, '#');
        if (hash) *hash = 0;
        char *addr = strtok(line, " \t\r\n");
        if (!addr) continue;
        BOOL is_v4 = strcmp(addr, "0.0.0.0") == 0 || strcmp(addr, "127.0.0.1") == 0;
        BOOL is_v6 = strcmp(addr, "::") == 0 || strcmp(addr, "::1") == 0;
        if (!is_v4 && !is_v6) continue;
        for (char *name; (name = strtok(NULL, " \t\r\n"));)
            for (size_t i = 0; i < HOST_COUNT; i++)
                if (_stricmp(name, g_hosts[i]) == 0) {
                    if (is_v4) v4[i] = TRUE;
                    else v6[i] = TRUE;
                }
    }
    fclose(f);

    BOOL all = TRUE;
    for (size_t i = 0; i < HOST_COUNT; i++)
        if (!v4[i] || !v6[i]) {
            log_msg("/etc/hosts doesn't block %hs over %hs", g_hosts[i], !v4[i] ? "IPv4" : "IPv6");
            all = FALSE;
        }
    return all;
}

BOOL hosts_blocked(void) {
    if (!hosts_file_blocks_all()) return FALSE;

    WSADATA wsa;
    if (WSAStartup(MAKEWORD(2, 2), &wsa) != 0) return FALSE;
    BOOL all = TRUE;
    for (size_t i = 0; i < HOST_COUNT; i++)
        if (!resolves_nowhere(g_hosts[i], AF_INET) || !resolves_nowhere(g_hosts[i], AF_INET6))
            all = FALSE;
    WSACleanup();
    return all;
}

// Wine's own way of starting a Mac program, the one winebrowser uses.
typedef LONG (WINAPI *unix_spawn_fn)(char *const argv[], int wait);

// Removes any earlier block of ours, adds a fresh one and flushes the DNS cache. It runs as
// root, so it's built from the fixed host list only.
static void block_script(char *out, size_t len) {
    int n = snprintf(out, len, "do shell script \"/usr/bin/sed -i '' '/^# NotHoyo begin$/,/^# NotHoyo end$/d' /etc/hosts"
                               " && { test -z \\\"$(/usr/bin/tail -c 1 /etc/hosts)\\\" || echo;"
                               " echo '# NotHoyo begin';");
    for (size_t i = 0; i < HOST_COUNT; i++)
        n += snprintf(out + n, len - n, " echo '0.0.0.0 %s'; echo ':: %s';", g_hosts[i], g_hosts[i]);
    snprintf(out + n, len - n, " echo '# NotHoyo end'; } >> /etc/hosts"
                               " && /usr/bin/dscacheutil -flushcache && /usr/bin/killall -HUP mDNSResponder\""
                               " with prompt \"" BLOCK_PROMPT "\" with administrator privileges");
}

BOOL hosts_block(void) {
    unix_spawn_fn spawn = (unix_spawn_fn)(void *)GetProcAddress(GetModuleHandleW(L"ntdll.dll"),
                                                                "__wine_unix_spawnvp");
    if (!spawn) {
        log_msg("can't start Mac programs from here");
        return FALSE;
    }

    static char script[4096];
    block_script(script, sizeof(script));
    char *argv[] = { "/usr/bin/osascript", "-e", script, NULL };
    LONG status = spawn(argv, 1);
    log_msg("asked macOS to block the analytics hosts (status %ld)", status);

    // The DNS cache can take a moment to let go.
    for (int i = 0; i < 6; i++) {
        if (hosts_blocked()) return TRUE;
        Sleep(500);
    }
    return FALSE;
}
