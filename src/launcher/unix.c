#include "unix.h"
#include "log.h"

#include <stdio.h>

// Wine's own way of starting a Mac program, the one winebrowser uses.
typedef LONG (WINAPI *unix_spawn_fn)(char *const argv[], int wait);
typedef char *(CDECL *unix_name_fn)(const WCHAR *);

BOOL unix_script(const wchar_t *dir, const wchar_t *script, const char *verb, const wchar_t *arg_path) {
    unix_spawn_fn spawn = (unix_spawn_fn)(void *)GetProcAddress(GetModuleHandleW(L"ntdll.dll"),
                                                                "__wine_unix_spawnvp");
    unix_name_fn unix_name = (unix_name_fn)(void *)GetProcAddress(GetModuleHandleW(L"kernel32.dll"),
                                                                  "wine_get_unix_file_name");
    if (!spawn || !unix_name) {
        log_msg("can't start Mac programs from here");
        return FALSE;
    }

    wchar_t file[MAX_PATH];
    _snwprintf(file, MAX_PATH, L"%ls\\%ls", dir, script);
    file[MAX_PATH - 1] = 0;
    char *path = unix_name(file);
    if (!path) {
        log_msg("couldn't find %ls", file);
        return FALSE;
    }

    char *arg = arg_path ? unix_name(arg_path) : NULL;
    if (arg_path && !arg) {
        log_msg("couldn't find %ls", arg_path);
        HeapFree(GetProcessHeap(), 0, path);
        return FALSE;
    }

    char *argv[5] = { "/bin/sh", path };
    int n = 2;
    if (verb) argv[n++] = (char *)verb;
    if (arg) argv[n++] = arg;
    argv[n] = NULL;
    LONG status = spawn(argv, 1);
    HeapFree(GetProcessHeap(), 0, path);
    HeapFree(GetProcessHeap(), 0, arg);
    log_msg("%ls %hs: %ld", script, verb ? verb : "", status);
    return status == 0;
}
