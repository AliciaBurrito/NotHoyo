#include "unix.h"
#include "log.h"

#include <stdio.h>
#include <string.h>

// Wine's own way of starting a Mac program, the one winebrowser uses.
typedef LONG (WINAPI *unix_spawn_fn)(char *const argv[], int wait);
typedef char *(CDECL *unix_name_fn)(const WCHAR *);

static unix_spawn_fn spawn;
static unix_name_fn unix_name;

static BOOL have_wine(void) {
    if (!spawn) spawn = (unix_spawn_fn)(void *)GetProcAddress(GetModuleHandleW(L"ntdll.dll"), "__wine_unix_spawnvp");
    if (!unix_name)
        unix_name = (unix_name_fn)(void *)GetProcAddress(GetModuleHandleW(L"kernel32.dll"), "wine_get_unix_file_name");
    return spawn && unix_name;
}

// Runs `nothoyo` from dir with args, which ends in NULL, and returns its exit status, or -1 if
// it couldn't be started.
static LONG run_nothoyo(const wchar_t *dir, char **args) {
    wchar_t file[MAX_PATH];
    _snwprintf(file, MAX_PATH, L"%ls\\nothoyo", dir);
    file[MAX_PATH - 1] = 0;
    char *path = unix_name(file);
    if (!path) {
        log_msg("couldn't find %ls", file);
        return -1;
    }

    char *argv[12] = { "/bin/sh", path };
    int n = 2;
    while (*args && n < 11) argv[n++] = *args++;
    argv[n] = NULL;
    LONG status = spawn(argv, 1);
    HeapFree(GetProcessHeap(), 0, path);
    return status;
}

BOOL unix_nothoyo(const wchar_t *dir, const char *cmd, const char *verb, const wchar_t *arg_path) {
    if (!have_wine()) {
        log_msg("can't start Mac programs from here");
        return FALSE;
    }

    char *arg = arg_path ? unix_name(arg_path) : NULL;
    if (arg_path && !arg) {
        log_msg("couldn't find %ls", arg_path);
        return FALSE;
    }

    char *args[4] = { (char *)cmd };
    int n = 1;
    if (verb) args[n++] = (char *)verb;
    if (arg) args[n++] = arg;
    args[n] = NULL;
    LONG status = run_nothoyo(dir, args);
    HeapFree(GetProcessHeap(), 0, arg);
    log_msg("nothoyo %hs %hs: %ld", cmd, verb ? verb : "", status);
    return status == 0;
}

int unix_dialog(const wchar_t *dir, const wchar_t *message, const char *kind, const char *b1,
                const char *b2, const char *b3) {
    int len = WideCharToMultiByte(CP_UTF8, 0, message, -1, NULL, 0, NULL, NULL);
    char *text = have_wine() && len ? HeapAlloc(GetProcessHeap(), 0, len) : NULL;
    LONG status = -1;
    if (text) {
        WideCharToMultiByte(CP_UTF8, 0, message, -1, text, len, NULL, NULL);
        char *args[7] = { "dialog", text, (char *)kind };
        int n = 3;
        if (b1) args[n++] = (char *)b1;
        if (b2) args[n++] = (char *)b2;
        if (b3) args[n++] = (char *)b3;
        args[n] = NULL;
        status = run_nothoyo(dir, args);
        HeapFree(GetProcessHeap(), 0, text);
    }

    // No Mac side to ask, so a Windows message box will have to do.
    if (status < 0) {
        UINT style = (b2 ? MB_OKCANCEL : MB_OK) | (strcmp(kind, "stop") == 0 ? MB_ICONERROR : MB_ICONINFORMATION);
        if (MessageBoxW(NULL, message, L"NotHoyo", style) != IDOK) return 0;
        return b3 ? 3 : b2 ? 2 : 1;
    }
    log_msg("dialog answered %ld", status);
    return status > 10 && status <= 13 ? (int)(status - 10) : 0;
}
