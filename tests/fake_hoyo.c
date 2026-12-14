// Stand-in for HoYoPlay and a game, run by tests/run.sh. Named launcher.exe, HYP.exe or
// HYPWorker.exe, it acts like HoYoPlay's own. Under any other name it's the game.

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
                       const wchar_t *game, const char *how, const wchar_t *args) {
    wchar_t cmd[1024];
    _snwprintf(cmd, 1024, L"\"%ls\" %ls", game, args);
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

// Reads what the worker prints, through a pipe like HoYoPlay does.
static void ask_worker(const char *query) {
    SECURITY_ATTRIBUTES sa = { .nLength = sizeof(sa), .bInheritHandle = TRUE };
    HANDLE rd, wr;
    if (!CreatePipe(&rd, &wr, &sa, 0)) return;
    SetHandleInformation(rd, HANDLE_FLAG_INHERIT, 0);

    wchar_t cmd[1024];
    _snwprintf(cmd, 1024, L"\"%ls\\HYPWorker.exe\" %hs {\"crashDir\":\"C:\\\\x\"}", g_dir, query);
    STARTUPINFOW si = { .cb = sizeof(si), .dwFlags = STARTF_USESTDHANDLES, .hStdOutput = wr,
                        .hStdError = wr };
    PROCESS_INFORMATION pi;
    say("asking the worker for %s", query);
    BOOL ok = CreateProcessW(NULL, cmd, NULL, NULL, TRUE, CREATE_NO_WINDOW, NULL, NULL, &si, &pi);
    CloseHandle(wr);
    if (!ok) { say("  failed %lu", GetLastError()); CloseHandle(rd); return; }

    char out[1024];
    DWORD got = 0, n;
    while (got < sizeof(out) - 1 && ReadFile(rd, out + got, sizeof(out) - 1 - got, &n, NULL) && n)
        got += n;
    out[got] = 0;
    if (got && out[got - 1] == '\n') out[got - 1] = 0;
    say("  worker said %s", out);
    CloseHandle(rd);
    CloseHandle(pi.hThread);
    wait_child(pi.hProcess);
}

// What Wine's WMI reads for the GPU name HoYoPlay reports.
static void read_gpu(void) {
    HKEY key;
    if (RegOpenKeyExW(HKEY_LOCAL_MACHINE, L"System\\CurrentControlSet\\Control\\Class\\"
                      L"{4d36e968-e325-11ce-bfc1-08002be10318}\\0000", 0, KEY_READ, &key)) {
        say("no GPU key");
        return;
    }
    static const wchar_t *names[] = { L"DriverDesc", L"DriverVersion" };
    for (int i = 0; i < 2; i++) {
        wchar_t v[256] = L"";
        DWORD size = sizeof(v) - sizeof(wchar_t), type = 0;
        LSTATUS r = RegQueryValueExW(key, names[i], NULL, &type, (BYTE *)v, &size);
        say("GPU %ls: %ls (%ld)", names[i], v, (long)r);
    }
    RegCloseKey(key);
}

// A game's exe under the fake HoYoPlay's games folder.
static void game_path(const wchar_t *file, wchar_t *out) {
    _snwprintf(out, MAX_PATH, L"%ls\\..\\games\\%ls", g_dir, file);
    GetFullPathNameW(out, MAX_PATH, out, NULL);
}

static void be_hyp(void) {
    wchar_t game[MAX_PATH], other[MAX_PATH];
    game_path(L"Star Rail Games\\StarRail.exe", game);

    // NotProton normally loads the hook when HYP.exe starts. There's no NotProton here, so load
    // it ourselves, unless the test wants to see what happens without it.
    wchar_t hook[MAX_PATH];
    HMODULE loaded = NULL;
    if (GetEnvironmentVariableW(L"FAKE_HOYO_HOOK", hook, MAX_PATH)) loaded = LoadLibraryW(hook);
    say("hook %s", loaded ? "is loaded" : "isn't loaded");

    // Then HoYoPlay's own HYLauncher.dll, which tells nothoyo.exe the hook's chance has passed.
    wchar_t hyl[MAX_PATH];
    _snwprintf(hyl, MAX_PATH, L"%ls\\HYLauncher.dll", g_dir);
    if (LoadLibraryW(hyl)) Sleep(1500);
    else say("no HYLauncher.dll");

    read_gpu();
    ask_worker("dx12_gpu_list");
    ask_worker("dx_feature_level");

    start_with(CreateProcessW, game, "static import", L"-test-arg 1");

    typeof(CreateProcessW) *dyn = (void *)GetProcAddress(GetModuleHandleW(L"kernel32.dll"), "CreateProcessW");
    start_with(dyn, game, "GetProcAddress", L"-test-arg 1");

    say("starting game via ShellExecuteExW");
    SHELLEXECUTEINFOW sei = { .cbSize = sizeof(sei), .fMask = SEE_MASK_NOCLOSEPROCESS,
                              .lpFile = game, .lpParameters = L"-test-arg 2", .nShow = SW_SHOW };
    if (ShellExecuteExW(&sei) && sei.hProcess) wait_child(sei.hProcess);
    else say("  failed %lu", GetLastError());

    game_path(L"Genshin Impact Game\\GenshinImpact.exe", other);
    start_with(CreateProcessW, other, "Genshin", L"");
    game_path(L"YuanShen Game\\YuanShen.exe", other);
    start_with(CreateProcessW, other, "Genshin CN", L"");

    // ZZZ, with Launch with DX12 ticked and then not.
    game_path(L"ZenlessZoneZero Game\\ZenlessZoneZero.exe", other);
    start_with(CreateProcessW, other, "DX12 ticked", L"-use-d3d12");
    start_with(CreateProcessW, other, "DX12 unticked", L"");

    game_path(L"Honkai Impact 3rd Game\\BH3.exe", other);
    start_with(CreateProcessW, other, "HI3", L"");

    game_path(L"Petit Planet Game\\PetitPlanet.exe", other);
    start_with(CreateProcessW, other, "Petit Planet", L"");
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
    } else if (_wcsicmp(name, L"HYPWorker.exe") == 0) {
        DWORD n;
        static const char none[] = "{\"gpus\":[]}\n";
        WriteFile(GetStdHandle(STD_OUTPUT_HANDLE), none, sizeof(none) - 1, &n, NULL);
    } else {
        say("game %ls running, args: %ls", name, cmd);
        Sleep(3000);
    }
    return 0;
}
