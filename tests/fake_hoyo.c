// Stand-in for HoYoPlay and a game, for testing the plumbing in a scratch prefix.
// What it does depends on the name it's copied to:
//   launcher.exe  starts <root>\1.0.0\HYP.exe and leaves, like the real stub
//   HYP.exe       waits for the hook, then "starts the game" three different ways
//   anything else sleeps a few seconds, standing in for a game
// tests/run.sh runs this, so there's no need to start it by hand.

#include <windows.h>
#include <shellapi.h>
#include <stdio.h>
#include <wchar.h>

static wchar_t g_dir[MAX_PATH];

static void say(const char *fmt, ...) {
    char line[1024];
    va_list ap;
    va_start(ap, fmt);
    vsnprintf(line, sizeof(line), fmt, ap);
    va_end(ap);

    wchar_t path[MAX_PATH];
    GetEnvironmentVariableW(L"LOCALAPPDATA", path, MAX_PATH);
    wcscat(path, L"\\NotHoyo\\fake_hoyo.log");
    FILE *f = _wfopen(path, L"a");
    if (f) { fprintf(f, "[%lu] %s\n", GetCurrentProcessId(), line); fclose(f); }
}

static void wait_child(HANDLE p) {
    WaitForSingleObject(p, 60000);
    DWORD code = 0;
    GetExitCodeProcess(p, &code);
    say("  child exited %lu", code);
    CloseHandle(p);
}

static void start_with(BOOL (WINAPI *create)(LPCWSTR, LPWSTR, LPSECURITY_ATTRIBUTES,
                                             LPSECURITY_ATTRIBUTES, BOOL, DWORD, LPVOID,
                                             LPCWSTR, LPSTARTUPINFOW, LPPROCESS_INFORMATION),
                       const wchar_t *game, const char *how) {
    wchar_t cmd[1024];
    _snwprintf(cmd, 1024, L"\"%ls\" -test-arg 1", game);
    STARTUPINFOW si = { .cb = sizeof(si) };
    PROCESS_INFORMATION pi;
    say("starting game via %s", how);
    if (!create(NULL, cmd, NULL, NULL, FALSE, 0, NULL, NULL, &si, &pi)) {
        say("  failed %lu", GetLastError());
        return;
    }
    CloseHandle(pi.hThread);
    wait_child(pi.hProcess);
}

static void be_hyp(void) {
    wchar_t game[MAX_PATH];
    _snwprintf(game, MAX_PATH, L"%ls\\..\\games\\Star Rail Games\\StarRail.exe", g_dir);
    GetFullPathNameW(game, MAX_PATH, game, NULL);

    // NotProton normally loads the hook when HYP.exe starts. There's no NotProton here, so load
    // it ourselves, unless the test wants to see what happens without it.
    wchar_t hook[MAX_PATH];
    HMODULE loaded = NULL;
    if (GetEnvironmentVariableW(L"FAKE_HOYO_HOOK", hook, MAX_PATH)) loaded = LoadLibraryW(hook);
    say("hook %s", loaded ? "is loaded" : "isn't loaded");

    start_with(CreateProcessW, game, "static import");

    typeof(CreateProcessW) *dyn = (void *)GetProcAddress(GetModuleHandleW(L"kernel32.dll"), "CreateProcessW");
    start_with(dyn, game, "GetProcAddress");

    say("starting game via ShellExecuteExW");
    SHELLEXECUTEINFOW sei = { .cbSize = sizeof(sei), .fMask = SEE_MASK_NOCLOSEPROCESS,
                              .lpFile = game, .lpParameters = L"-test-arg 2", .nShow = SW_SHOW };
    if (ShellExecuteExW(&sei) && sei.hProcess) wait_child(sei.hProcess);
    else say("  failed %lu", GetLastError());
}

static void be_launcher(void) {
    wchar_t hyp[MAX_PATH];
    _snwprintf(hyp, MAX_PATH, L"\"%ls\\1.0.0\\HYP.exe\"", g_dir);
    STARTUPINFOW si = { .cb = sizeof(si) };
    PROCESS_INFORMATION pi;
    say("launcher starting HYP");
    if (CreateProcessW(NULL, hyp, NULL, NULL, FALSE, 0, NULL, NULL, &si, &pi)) {
        CloseHandle(pi.hThread);
        CloseHandle(pi.hProcess);
    }
}

int WINAPI wWinMain(HINSTANCE inst, HINSTANCE prev, LPWSTR cmd, int show) {
    (void)inst; (void)prev; (void)show;
    wchar_t self[MAX_PATH];
    GetModuleFileNameW(NULL, self, MAX_PATH);
    wcscpy(g_dir, self);
    *wcsrchr(g_dir, L'\\') = 0;
    const wchar_t *name = wcsrchr(self, L'\\') + 1;

    if (_wcsicmp(name, L"launcher.exe") == 0) {
        be_launcher();
    } else if (_wcsicmp(name, L"HYP.exe") == 0) {
        be_hyp();
    } else {
        say("game %ls running, args: %ls", name, cmd);
        Sleep(3000);
    }
    return 0;
}
