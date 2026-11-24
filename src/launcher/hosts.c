// The analytics servers are blocked in the Mac's /etc/hosts by nothoyo-hosts, which keeps the
// list. NotProton's Compatibility page runs the same script.

#include "hosts.h"
#include "log.h"

#include <stdio.h>

// Wine's own way of starting a Mac program, the one winebrowser uses.
typedef LONG (WINAPI *unix_spawn_fn)(char *const argv[], int wait);
typedef char *(CDECL *unix_name_fn)(const WCHAR *);

static BOOL run_hosts(const wchar_t *dir, const char *verb) {
    unix_spawn_fn spawn = (unix_spawn_fn)(void *)GetProcAddress(GetModuleHandleW(L"ntdll.dll"),
                                                                "__wine_unix_spawnvp");
    unix_name_fn unix_name = (unix_name_fn)(void *)GetProcAddress(GetModuleHandleW(L"kernel32.dll"),
                                                                  "wine_get_unix_file_name");
    if (!spawn || !unix_name) {
        log_msg("can't start Mac programs from here");
        return FALSE;
    }

    wchar_t script[MAX_PATH];
    _snwprintf(script, MAX_PATH, L"%ls\\nothoyo-hosts", dir);
    script[MAX_PATH - 1] = 0;
    char *path = unix_name(script);
    if (!path) {
        log_msg("couldn't find %ls", script);
        return FALSE;
    }

    char *argv[] = { "/bin/sh", path, (char *)verb, NULL };
    LONG status = spawn(argv, 1);
    HeapFree(GetProcessHeap(), 0, path);
    log_msg("nothoyo-hosts %hs: %ld", verb, status);
    return status == 0;
}

BOOL hosts_blocked(const wchar_t *dir) {
    return run_hosts(dir, "check");
}

BOOL hosts_block(const wchar_t *dir) {
    return run_hosts(dir, "block");
}
