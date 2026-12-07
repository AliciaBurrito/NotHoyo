#include "process.h"
#include "log.h"

#include <tlhelp32.h>
#include <wchar.h>

void proc_each(proc_visit_fn visit, void *ctx) {
    HANDLE snap = CreateToolhelp32Snapshot(TH32CS_SNAPPROCESS, 0);
    if (snap == INVALID_HANDLE_VALUE) return;

    PROCESSENTRY32W entry = { .dwSize = sizeof(entry) };
    for (BOOL ok = Process32FirstW(snap, &entry); ok; ok = Process32NextW(snap, &entry)) {
        HANDLE p = OpenProcess(PROCESS_QUERY_LIMITED_INFORMATION, FALSE, entry.th32ProcessID);
        if (!p) continue;

        wchar_t image[MAX_PATH];
        DWORD len = MAX_PATH;
        BOOL have = QueryFullProcessImageNameW(p, 0, image, &len);
        CloseHandle(p);

        if (have && !visit(entry.th32ProcessID, image, ctx)) break;
    }
    CloseHandle(snap);
}

HANDLE proc_start(wchar_t *cmdline, const wchar_t *cwd, DWORD flags) {
    STARTUPINFOW si = { .cb = sizeof(si) };
    PROCESS_INFORMATION pi;
    log_msg("starting %ls", cmdline);
    if (!CreateProcessW(NULL, cmdline, NULL, NULL, FALSE, flags, NULL, cwd, &si, &pi)) {
        log_msg("CreateProcess failed (%lu)", GetLastError());
        return NULL;
    }
    CloseHandle(pi.hThread);
    return pi.hProcess;
}

BOOL proc_has_module(DWORD pid, const wchar_t *name) {
    HANDLE snap = CreateToolhelp32Snapshot(TH32CS_SNAPMODULE, pid);
    if (snap == INVALID_HANDLE_VALUE) return FALSE;

    MODULEENTRY32W entry = { .dwSize = sizeof(entry) };
    BOOL found = FALSE;
    for (BOOL ok = Module32FirstW(snap, &entry); ok && !found; ok = Module32NextW(snap, &entry)) {
        // A DLL loaded by its Unix path is named after the whole path, slashes and all.
        const wchar_t *file = entry.szModule;
        for (const wchar_t *c = file; *c; c++)
            if (*c == L'/' || *c == L'\\') file = c + 1;
        found = _wcsicmp(file, name) == 0;
    }
    CloseHandle(snap);
    return found;
}

typedef struct {
    const wchar_t *image;
    BOOL found;
} find_ctx;

static BOOL find_image(DWORD pid, const wchar_t *image, void *ctx) {
    (void)pid;
    find_ctx *f = ctx;
    if (_wcsicmp(image, f->image) == 0) {
        f->found = TRUE;
        return FALSE;
    }
    return TRUE;
}

void proc_wait_for_image(const wchar_t *image, DWORD appear_ms) {
    BOOL seen = FALSE;
    DWORD start = GetTickCount();

    for (;;) {
        find_ctx f = { image, FALSE };
        proc_each(find_image, &f);

        if (f.found && !seen) log_msg("game is up");
        if (!f.found && seen) break;
        if (!f.found && !seen && GetTickCount() - start > appear_ms) {
            log_msg("game never showed up, giving up");
            return;
        }
        seen |= f.found;
        Sleep(1000);
    }
    log_msg("game exited");
}
