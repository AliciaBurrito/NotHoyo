#include "unix.h"
#include "log.h"

#include <stdio.h>
#include <string.h>

// Wine's own way of starting a Mac program, the one winebrowser uses.
typedef LONG (WINAPI *unix_spawn_fn)(char *const argv[], int wait);
typedef char *(CDECL *unix_name_fn)(const WCHAR *);

BOOL unix_nothoyo(const wchar_t *dir, const char *cmd, const char *verb, const wchar_t *arg_path) {
    unix_spawn_fn spawn = (unix_spawn_fn)(void *)GetProcAddress(GetModuleHandleW(L"ntdll.dll"),
                                                                "__wine_unix_spawnvp");
    unix_name_fn unix_name = (unix_name_fn)(void *)GetProcAddress(GetModuleHandleW(L"kernel32.dll"),
                                                                  "wine_get_unix_file_name");
    if (!spawn || !unix_name) {
        log_msg("can't start Mac programs from here");
        return FALSE;
    }

    wchar_t file[MAX_PATH];
    _snwprintf(file, MAX_PATH, L"%ls\\nothoyo", dir);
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

    char *argv[6] = { "/bin/sh", path, (char *)cmd };
    int n = 3;
    if (verb) argv[n++] = (char *)verb;
    if (arg) argv[n++] = arg;
    argv[n] = NULL;
    LONG status = spawn(argv, 1);
    HeapFree(GetProcessHeap(), 0, path);
    HeapFree(GetProcessHeap(), 0, arg);
    log_msg("nothoyo %hs %hs: %ld", cmd, verb ? verb : "", status);
    return status == 0;
}

int unix_dialog(const wchar_t *dir, const wchar_t *message, const char *kind, const char *b1,
                const char *b2, const char *b3) {
    unix_spawn_fn spawn = (unix_spawn_fn)(void *)GetProcAddress(GetModuleHandleW(L"ntdll.dll"),
                                                                "__wine_unix_spawnvp");
    unix_name_fn unix_name = (unix_name_fn)(void *)GetProcAddress(GetModuleHandleW(L"kernel32.dll"),
                                                                  "wine_get_unix_file_name");
    wchar_t file[MAX_PATH];
    _snwprintf(file, MAX_PATH, L"%ls\\nothoyo", dir);
    file[MAX_PATH - 1] = 0;
    char *path = spawn && unix_name ? unix_name(file) : NULL;
    int len = WideCharToMultiByte(CP_UTF8, 0, message, -1, NULL, 0, NULL, NULL);
    char *text = path && len ? HeapAlloc(GetProcessHeap(), 0, len) : NULL;
    if (!text) {
        if (path) HeapFree(GetProcessHeap(), 0, path);
        UINT style = (b2 ? MB_OKCANCEL : MB_OK) |
                     (strcmp(kind, "stop") == 0 ? MB_ICONERROR : MB_ICONINFORMATION);
        if (MessageBoxW(NULL, message, L"NotHoyo", style) != IDOK) return 0;
        return b3 ? 3 : b2 ? 2 : 1;
    }
    WideCharToMultiByte(CP_UTF8, 0, message, -1, text, len, NULL, NULL);

    char *argv[9] = { "/bin/sh", path, "dialog", text, (char *)kind };
    int n = 5;
    if (b1) argv[n++] = (char *)b1;
    if (b2) argv[n++] = (char *)b2;
    if (b3) argv[n++] = (char *)b3;
    argv[n] = NULL;
    LONG status = spawn(argv, 1);
    HeapFree(GetProcessHeap(), 0, path);
    HeapFree(GetProcessHeap(), 0, text);
    log_msg("dialog answered %ld", status);
    return status > 10 && status <= 13 ? (int)(status - 10) : 0;
}
