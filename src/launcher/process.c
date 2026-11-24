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

BOOL proc_load_dll(DWORD pid, const wchar_t *dll) {
    HANDLE p = OpenProcess(PROCESS_CREATE_THREAD | PROCESS_VM_OPERATION | PROCESS_VM_WRITE |
                           PROCESS_QUERY_INFORMATION, FALSE, pid);
    if (!p) {
        log_msg("couldn't open %lu (%lu)", pid, GetLastError());
        return FALSE;
    }

    BOOL ok = FALSE;
    size_t size = (wcslen(dll) + 1) * sizeof(wchar_t);
    void *remote = VirtualAllocEx(p, NULL, size, MEM_COMMIT | MEM_RESERVE, PAGE_READWRITE);
    if (remote && WriteProcessMemory(p, remote, dll, size, NULL)) {
        // kernel32 sits at the same address in every process of the prefix.
        LPTHREAD_START_ROUTINE load = (LPTHREAD_START_ROUTINE)(void *)GetProcAddress(
            GetModuleHandleW(L"kernel32.dll"), "LoadLibraryW");
        HANDLE t = CreateRemoteThread(p, NULL, 0, load, remote, 0, NULL);
        if (t) {
            DWORD code = 0;
            WaitForSingleObject(t, 10000);
            GetExitCodeThread(t, &code);
            CloseHandle(t);
            ok = code != 0;
        }
    }
    log_msg("loading the hook into %lu %s", pid, ok ? "worked" : "failed");

    if (remote) VirtualFreeEx(p, remote, 0, MEM_RELEASE);
    CloseHandle(p);
    return ok;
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
