#include "log.h"

#include <windows.h>
#include <stdarg.h>
#include <stdio.h>

static const char *g_tag = "nothoyo";
static wchar_t g_path[MAX_PATH];

void log_init(const char *tag) {
    g_tag = tag;

    wchar_t dir[MAX_PATH];
    // No log if there isn't room left for \NotHoyo\nothoyo.old.log.
    DWORD n = GetEnvironmentVariableW(L"LOCALAPPDATA", dir, MAX_PATH);
    if (!n || n > MAX_PATH - 32) return;
    wcscat(dir, L"\\NotHoyo");
    CreateDirectoryW(dir, NULL);
    _snwprintf(g_path, MAX_PATH, L"%ls\\nothoyo.log", dir);

    // Past a megabyte it starts again, keeping the last one as nothoyo.old.log.
    WIN32_FILE_ATTRIBUTE_DATA info;
    if (GetFileAttributesExW(g_path, GetFileExInfoStandard, &info)
        && (info.nFileSizeHigh || info.nFileSizeLow > 1024 * 1024)) {
        wchar_t old[MAX_PATH];
        _snwprintf(old, MAX_PATH, L"%ls\\nothoyo.old.log", dir);
        MoveFileExW(g_path, old, MOVEFILE_REPLACE_EXISTING);
    }
}

void log_msg(const char *fmt, ...) {
    if (!g_path[0]) return;

    char line[4096];
    SYSTEMTIME t;
    GetLocalTime(&t);
    int n = snprintf(line, sizeof(line), "%02d:%02d:%02d [%s %lu] ", t.wHour, t.wMinute,
                     t.wSecond, g_tag, GetCurrentProcessId());

    va_list ap;
    va_start(ap, fmt);
    vsnprintf(line + n, sizeof(line) - n - 2, fmt, ap);
    va_end(ap);
    strcat(line, "\r\n");

    // Several processes share this file, and plain appends lost lines under Wine, so
    // writes take turns.
    HANDLE lock = CreateMutexW(NULL, FALSE, L"Local\\NotHoyoLog");
    if (lock) WaitForSingleObject(lock, 2000);

    HANDLE f = CreateFileW(g_path, FILE_APPEND_DATA, FILE_SHARE_READ | FILE_SHARE_WRITE, NULL,
                           OPEN_ALWAYS, FILE_ATTRIBUTE_NORMAL, NULL);
    if (f != INVALID_HANDLE_VALUE) {
        DWORD written;
        WriteFile(f, line, (DWORD)strlen(line), &written, NULL);
        CloseHandle(f);
    }

    if (lock) {
        ReleaseMutex(lock);
        CloseHandle(lock);
    }
}
