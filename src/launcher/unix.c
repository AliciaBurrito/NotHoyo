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

    char *argv[20] = { "/bin/sh", path };
    int n = 2;
    while (*args && n < 19) argv[n++] = *args++;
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

static char *utf8(const wchar_t *s) {
    int len = WideCharToMultiByte(CP_UTF8, 0, s, -1, NULL, 0, NULL, NULL);
    char *out = len ? HeapAlloc(GetProcessHeap(), 0, len) : NULL;
    if (out) WideCharToMultiByte(CP_UTF8, 0, s, -1, out, len, NULL, NULL);
    return out;
}

void unix_fill(wchar_t *out, int len, const wchar_t *message, const wchar_t *const *values) {
    int nvalues = 0;
    while (values && values[nvalues]) nvalues++;

    int at = 0;
    for (const wchar_t *p = message; *p && at < len - 1; p++) {
        // A missing value stays as it is.
        if (p[0] == L'{' && p[1] >= L'1' && p[1] <= L'9' && p[2] == L'}' && p[1] - L'0' <= nvalues) {
            for (const wchar_t *v = values[p[1] - L'1']; *v && at < len - 1; v++) out[at++] = *v;
            p += 2;
        } else {
            out[at++] = *p;
        }
    }
    out[at] = 0;
}

int unix_dialog(const wchar_t *dir, const char *kind, const wchar_t *message, const wchar_t *const *values,
                const char *b1, const char *b2, const char *b3) {
    LONG status = -1;
    if (have_wine()) {
        char *text = utf8(message), *texts[4] = { NULL };
        int nvalues = 0;
        BOOL ok = text != NULL;
        while (values && values[nvalues] && nvalues < 4) {
            texts[nvalues] = utf8(values[nvalues]);
            ok = ok && texts[nvalues++];
        }
        if (ok) {
            char *args[12] = { "dialog", (char *)kind, text };
            int n = 3;
            for (int i = 0; i < nvalues; i++) args[n++] = texts[i];
            args[n++] = "--";
            if (b1) args[n++] = (char *)b1;
            if (b2) args[n++] = (char *)b2;
            if (b3) args[n++] = (char *)b3;
            args[n] = NULL;
            status = run_nothoyo(dir, args);
        }
        if (text) HeapFree(GetProcessHeap(), 0, text);
        for (int i = 0; i < nvalues; i++)
            if (texts[i]) HeapFree(GetProcessHeap(), 0, texts[i]);
    }

    // No Mac side to ask, so a Windows message box will have to do.
    if (status < 0) {
        wchar_t text[1024];
        unix_fill(text, 1024, message, values);
        UINT style = (b2 ? MB_OKCANCEL : MB_OK) | (strcmp(kind, "stop") == 0 ? MB_ICONERROR : MB_ICONINFORMATION);
        if (MessageBoxW(NULL, text, L"NotHoyo", style) != IDOK) return 0;
        return b3 ? 3 : b2 ? 2 : 1;
    }
    log_msg("dialog answered %ld", status);
    return status > 10 && status <= 13 ? (int)(status - 10) : 0;
}
