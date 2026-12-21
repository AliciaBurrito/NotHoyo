// Starts whatever Steam asked for, patched if it needs to be, and stays until the game is gone, as
// NotProton closes the prefix once this exits. A game picked in HoYoPlay goes to its own shortcut.

#include "cmdline.h"
#include "fps.h"
#include "games.h"
#include "log.h"
#include "lookup.h"
#include "paths.h"
#include "process.h"
#include "unix.h"

#include <stdio.h>
#include <wchar.h>

static wchar_t g_self_dir[MAX_PATH];
static wchar_t g_self_exe[MAX_PATH];

// Dry runs are for the tests, so nothing real gets started and nobody is there to click a dialog.
// Set but empty doesn't count, as a wrapper passing the variable along may leave it empty.
static BOOL dry_run(void) {
    wchar_t value[2];
    return GetEnvironmentVariableW(L"NOTHOYO_DRY_RUN", value, 2) > 0;
}

#define fail(...) fail_with(__VA_ARGS__, NULL)
static int fail_with(const wchar_t *message, ...) {
    const wchar_t *values[5] = { NULL };
    va_list ap;
    va_start(ap, message);
    for (int i = 0; i < 4 && (values[i] = va_arg(ap, const wchar_t *)); i++) {}
    va_end(ap);

    wchar_t msg[1024];
    unix_fill(msg, 1024, message, values);
    log_msg("refusing to launch: %ls", msg);
    if (!dry_run()) unix_dialog(g_self_dir, "stop", message, values, NULL, NULL, NULL);
    return 1;
}

static const wchar_t *number(DWORD n) {
    static wchar_t s[16];
    _snwprintf(s, 16, L"%lu", n);
    return s;
}

static BOOL find_other_self(DWORD pid, const wchar_t *image, void *ctx) {
    if (pid == GetCurrentProcessId() || _wcsicmp(image, g_self_exe) != 0) return TRUE;
    *(BOOL *)ctx = TRUE;
    return FALSE;
}

// Quietly checks for a newer NotHoyo as a launch starts, and asks about it once it's over. Skipped
// if another nothoyo.exe is running, since then HoYoPlay's Start Game started this one.
static void update(const char *verb) {
    BOOL nested = FALSE;
    if (dry_run()) return;
    proc_each(find_other_self, &nested);
    if (!nested) unix_nothoyo(g_self_dir, "update", verb, NULL);
}

static int wait_and_exit(HANDLE p) {
    DWORD code = 0;
    WaitForSingleObject(p, INFINITE);
    GetExitCodeProcess(p, &code);
    CloseHandle(p);
    log_msg("exited with %lu", code);
    return (int)code;
}

static void game_dir_of(const wchar_t *exe, wchar_t *out) {
    wcsncpy(out, exe, MAX_PATH - 1);
    out[MAX_PATH - 1] = 0;
    path_strip_last(out);
}

static const wchar_t *name_of(const game_info *game, const wchar_t *exe) {
    wchar_t dir[MAX_PATH];
    game_dir_of(exe, dir);
    return game_name(game, dir);
}

static int run_plain(const wchar_t *exe, const wchar_t *args) {
    static wchar_t cmd[CMDLINE_MAX];
    wchar_t dir[MAX_PATH];
    game_dir_of(exe, dir);
    _snwprintf(cmd, CMDLINE_MAX, L"\"%ls\" %ls", exe, args);

    HANDLE p = proc_start(cmd, dir, 0);
    if (!p) return fail(L"Couldn't start {1} (error {2}).", exe, number(GetLastError()));
    return wait_and_exit(p);
}

// Launch with DX12 is ticked, but ZZZ's own shortcut can't run it. -1 carries on in DX11.
static int offer_dx12(const wchar_t *exe) {
    if (unix_nothoyo(g_self_dir, "dx12", "ready", exe)) return -1;
    const wchar_t *name[] = { name_of(game_from_exe(exe), exe), NULL };
    int pick = unix_dialog(g_self_dir, "note", L"Launch with DX12 is ticked, but {1}'s Steam shortcut uses "
                           L"DXMT, which can't run DX12.\n\nNotHoyo can switch it to D3DMetal, which "
                           L"restarts Steam.", name, "Cancel", "Play in DX11", "Switch and Play");
    if (pick == 2) {
        unix_nothoyo(g_self_dir, "dx12", "dx11", NULL);
        return -1;
    }
    if (pick != 3) return 1;
    if (!unix_nothoyo(g_self_dir, "sync", "dx12", exe))
        return fail(L"{1} couldn't be switched to DX12.", name[0]);
    log_msg("switching ZZZ to D3DMetal, which restarts Steam");
    return 0;
}

// Every backend but DXMT runs DX12, in Rosetta 2 and ARM64 prefixes alike.
static BOOL dx12_possible(void) {
    wchar_t backend[32] = L"";
    GetEnvironmentVariableW(L"CX_GRAPHICS_BACKEND", backend, 32);
    return _wcsicmp(backend, L"dxmt") != 0;
}

// Starts ZZZ in DX12 unless HoYoPlay's Launch with DX12 was last unticked.
static int run_zzz(const wchar_t *exe, const wchar_t *args) {
    static wchar_t dx12[CMDLINE_MAX];
    // XXMI's mods are DX11 only.
    wchar_t xxmi[4] = L"";
    GetEnvironmentVariableW(L"NOTPROTON_NOTHOYO_ZENLESS_XXMI", xxmi, 4);
    if (wcscmp(xxmi, L"1") == 0) {
        log_msg("XXMI Mods is on, so starting in DX11");
        return run_plain(exe, args);
    }
    if (!unix_nothoyo(g_self_dir, "dx12", "get", exe)) {
        log_msg("Launch with DX12 is off, so DX11");
        return run_plain(exe, args);
    }
    if (!dx12_possible()) {
        int done = offer_dx12(exe);
        if (done >= 0) return done;
        log_msg("DXMT has no DX12, so DX11");
        return run_plain(exe, args);
    }
    if (wcsstr(args, L"-use-d3d12")) return run_plain(exe, args);
    _snwprintf(dx12, CMDLINE_MAX, L"%ls%ls-use-d3d12", args, *args ? L" " : L"");
    return run_plain(exe, dx12);
}

static BOOL game_version(const wchar_t *exe, char *version, int len) {
    wchar_t ini[MAX_PATH];
    game_dir_of(exe, ini);
    wcscat(ini, L"\\config.ini");

    wchar_t wide[64];
    GetPrivateProfileStringW(L"General", L"game_version", L"", wide, 64, ini);
    version[0] = 0;
    WideCharToMultiByte(CP_UTF8, 0, wide, -1, version, len, NULL, NULL);
    return version[0] != 0;
}

static int run_patched(const game_info *game, const wchar_t *exe, const wchar_t *args) {
    const wchar_t *name = name_of(game, exe);
    static wchar_t cmd[CMDLINE_MAX];
    wchar_t patcher[MAX_PATH], dir[MAX_PATH];

    char version[64];
    if (game->min_version) {
        if (!game_version(exe, version, sizeof(version)))
            return fail(L"Couldn't tell which version of {1} is installed, so it wasn't started.\n\n"
                        L"Open HoYoPlay and check the game is fully installed and up to date.", name);
        log_msg("%ls version is %s, need %s or newer", name, version, game->min_version);
        if (version_compare(version, game->min_version) < 0) {
            wchar_t have[64], need[64];
            _snwprintf(have, 64, L"%hs", version);
            _snwprintf(need, 64, L"%hs", game->min_version);
            return fail(L"{1} {2} is older than NotHoyo supports ({3} or newer), so it wasn't started.\n\n"
                        L"Update it in HoYoPlay.", name, have, need);
        }
    }

    _snwprintf(patcher, MAX_PATH, L"%ls\\patch\\jadeite.exe", g_self_dir);
    _snwprintf(dir, MAX_PATH, L"%ls\\patch", g_self_dir);
    static const wchar_t *needed[] = { L"jadeite.exe", L"launcher_payload.dll", L"game_payload.dll" };
    for (int i = 0; i < 3; i++) {
        wchar_t f[MAX_PATH];
        _snwprintf(f, MAX_PATH, L"%ls\\%ls", dir, needed[i]);
        if (!path_is_file(f))
            return fail(L"{1} is missing, so {2} wasn't started.\n\nRun NotHoyo's installer again to fix this.",
                        f, name);
    }

    // The patcher takes [game] [launcher or --] [game args...]
    if (*args) _snwprintf(cmd, CMDLINE_MAX, L"\"%ls\" \"%ls\" -- %ls", patcher, exe, args);
    else       _snwprintf(cmd, CMDLINE_MAX, L"\"%ls\" \"%ls\"", patcher, exe);

    if (dry_run()) {
        log_msg("dry run, would have run %ls", cmd);
        return run_plain(exe, args);
    }

    // NotProton loads the block library into the game's processes. Should that ever stop, the game
    // would reach the analytics servers, so it isn't started.
    if (!lookup_blocked())
        return fail(L"NotHoyo couldn't block HoYoverse's analytics servers, so {1} wasn't started. "
                    L"Reinstalling NotHoyo may fix this.", name);

    fps_apply();

    // The patcher is a console program, so keep Wine from opening a console window for it.
    HANDLE p = proc_start(cmd, dir, CREATE_NO_WINDOW);
    if (!p) return fail(L"Couldn't start the patcher (error {1}).", number(GetLastError()));

    // The patcher only lives long enough to hand the game off.
    DWORD code = 0;
    WaitForSingleObject(p, 30000);
    GetExitCodeProcess(p, &code);
    CloseHandle(p);
    if (code != 0 && code != STILL_ACTIVE)
        return fail(L"The patcher couldn't start {1} (exit code {2}).", name, number(code));

    proc_wait_for_image(exe, 60000);
    update("offer");
    return 0;
}

// NotProton loads the hook into HYP.exe before HoYoPlay's own HYLauncher.dll, so HYLauncher.dll without
// the hook means it was missed and HoYoPlay is closed. Time alone is only a backstop for slow starts.
#define HOOK_WAIT_MS 30000

// Created by a Start Game hand-off that worked, and held until it exits.
#define HAND_OFF_EVENT L"Local\\NotHoyoHandOff"

typedef struct {
    const wchar_t *root;
    // HYP.exe processes still running. Ones that have gone are dropped after each look.
    struct { DWORD pid, seen; BOOL hooked, here; } hyp[64];
    int nhyp;
    int alive;
    BOOL unhooked, handed;
} watch_ctx;

static void check_hook(watch_ctx *w, DWORD pid) {
    int i = 0;
    while (i < w->nhyp && w->hyp[i].pid != pid) i++;
    if (i == w->nhyp) {
        if (w->nhyp == 64) {
            w->unhooked = TRUE;
            return;
        }
        w->hyp[w->nhyp].pid = pid;
        w->hyp[w->nhyp].seen = GetTickCount();
        w->hyp[w->nhyp++].hooked = FALSE;
    }
    w->hyp[i].here = TRUE;
    if (w->hyp[i].hooked) return;
    if (proc_has_module(pid, L"nothoyo_hook.dll")) {
        w->hyp[i].hooked = TRUE;
        log_msg("the hook is in HoYoPlay (%lu), %lu ms after it was first seen", pid,
                GetTickCount() - w->hyp[i].seen);
    } else if (proc_has_module(pid, L"HYLauncher.dll")) {
        log_msg("HoYoPlay (%lu) loaded HYLauncher.dll without the hook", pid);
        w->unhooked = TRUE;
    } else if (GetTickCount() - w->hyp[i].seen > HOOK_WAIT_MS) {
        log_msg("HoYoPlay (%lu) is running without the hook", pid);
        w->unhooked = TRUE;
    }
}

static BOOL watch_visit(DWORD pid, const wchar_t *image, void *ctx) {
    watch_ctx *w = ctx;
    if (pid == GetCurrentProcessId()) return TRUE;

    // Our own children count too, since they're Start Game hand-offs that haven't finished yet.
    BOOL ours = _wcsicmp(image, g_self_exe) == 0;
    BOOL inside = path_is_under(image, w->root);
    if (!ours && !inside) return TRUE;
    w->alive++;

    if (inside && _wcsicmp(path_file_name(image), L"HYP.exe") == 0) check_hook(w, pid);
    return TRUE;
}

static BOOL close_visit(DWORD pid, const wchar_t *image, void *ctx) {
    if (pid == GetCurrentProcessId() || !path_is_under(image, ctx)) return TRUE;
    HANDLE p = OpenProcess(PROCESS_TERMINATE, FALSE, pid);
    if (p) {
        TerminateProcess(p, 0);
        CloseHandle(p);
    }
    return TRUE;
}

static int run_hoyoplay(const wchar_t *exe, const wchar_t *args) {
    static wchar_t cmd[CMDLINE_MAX];
    wchar_t root[MAX_PATH], dir[MAX_PATH], dll[MAX_PATH];

    hoyoplay_root(exe, root, MAX_PATH);
    _snwprintf(dll, MAX_PATH, L"%ls\\nothoyo_hook.dll", g_self_dir);
    // Without the hook, Start Game would launch the game unpatched. Don't let that happen.
    if (!path_is_file(dll))
        return fail(L"{1} is missing, so HoYoPlay wasn't started.\n\nRun NotHoyo's installer again to fix this.", dll);

    log_msg("HoYoPlay at %ls", root);
    // The hook in HoYoPlay sends games back through us, so tell it where we are.
    SetEnvironmentVariableW(L"NOTHOYO_LAUNCHER", g_self_exe);
    game_dir_of(exe, dir);
    _snwprintf(cmd, CMDLINE_MAX, L"\"%ls\" %ls", exe, args);
    HANDLE p = proc_start(cmd, dir, 0);
    if (!p) return fail(L"Couldn't start HoYoPlay (error {1}).", number(GetLastError()));

    // launcher.exe hands off to HYP.exe and leaves, so the tree is what we wait on.
    watch_ctx w = { .root = root };
    int idle = 0;
    while (idle < 4) {
        w.alive = 0;
        for (int i = 0; i < w.nhyp; i++) w.hyp[i].here = FALSE;
        proc_each(watch_visit, &w);
        int kept = 0;
        for (int i = 0; i < w.nhyp; i++)
            if (w.hyp[i].here) w.hyp[kept++] = w.hyp[i];
        w.nhyp = kept;
        if (w.unhooked) {
            proc_each(close_visit, (void *)root);
            CloseHandle(p);
            return fail(L"HoYoPlay started without NotHoyo's hook, so NotHoyo closed it. Without the hook, "
                        L"Start Game would launch games unpatched.\n\nUpdate NotProton, then run NotHoyo's "
                        L"installer again.");
        }
        HANDLE handed = OpenEventW(SYNCHRONIZE, FALSE, HAND_OFF_EVENT);
        if (handed) {
            w.handed = TRUE;
            CloseHandle(handed);
        }
        BOOL launcher_done = WaitForSingleObject(p, 0) == WAIT_OBJECT_0;
        idle = (w.alive == 0 && launcher_done) ? idle + 1 : 0;
        Sleep(500);
    }
    CloseHandle(p);
    log_msg("HoYoPlay and its games are gone");
    // A game handed to its own shortcut is starting now, and offers the update once it closes.
    if (w.handed) log_msg("a game was handed off, so it offers any update once it closes");
    else update("offer");
    return 0;
}

// Every game runs from its own shortcut and prefix, so one picked in HoYoPlay or Steam's launch picker
// goes to Steam to start. HoYoPlay then closes, so its session doesn't sit next to the game's.
static int hand_off(const game_info *game, const wchar_t *exe, const wchar_t *root) {
    const wchar_t *shown = name_of(game, exe);
    if (dry_run()) {
        log_msg("dry run, would have handed %ls to Steam", exe);
        return 0;
    }
    if (!unix_nothoyo(g_self_dir, "open", NULL, exe)) {
        // Installed since NotHoyo last added shortcuts. Steam only takes new ones while closed.
        const wchar_t *name[] = { shown, NULL };
        int pick = unix_dialog(g_self_dir, "note", L"{1} isn't in your Steam library yet.\n\nNotHoyo can add it "
                               L"now, which restarts Steam, and then start it or leave it for later.", name,
                               "Cancel", "Add to Steam", "Add and Play");
        if (pick < 2) return 1;
        if (!unix_nothoyo(g_self_dir, "sync", pick == 3 ? "now" : "add", exe))
            return fail(L"{1} couldn't be added to Steam.", shown);
        log_msg("adding %ls to Steam, which restarts it", shown);
        return 0;
    }
    log_msg("handed %ls to its own Steam shortcut", shown);
    // Lets HoYoPlay's own nothoyo.exe see it, until this one exits.
    CreateEventW(NULL, TRUE, TRUE, HAND_OFF_EVENT);
    if (root[0]) proc_each(close_visit, (void *)root);
    // Steam's steam.exe only notices its program has gone if it's still running once steam.exe
    // has settled in, so don't leave straight away.
    Sleep(5000);
    return 0;
}

// Stands in for HYPWorker.exe's DX12 check, which only passes on D3DMetal and a GPU on
// HoYoPlay's list. The game runs from its own prefix anyway, so HoYoPlay's doesn't matter.
static int dx12_gpus(void) {
    static const char out[] =
        "{\"_hyp_query\":\"dx12_gpu_list\",\"gpus\":[{\"driverVersion\":\"\",\"name\":\"" DX12_GPU "\"}]}\n";
    DWORD wrote = 0;
    BOOL ok = WriteFile(GetStdHandle(STD_OUTPUT_HANDLE), out, sizeof(out) - 1, &wrote, NULL);
    log_msg("answered HoYoPlay's DX12 check%s", ok ? "" : ", but couldn't write it out");
    return ok ? 0 : 1;
}

int WINAPI wWinMain(HINSTANCE inst, HINSTANCE prev, LPWSTR unused, int show) {
    (void)inst; (void)prev; (void)unused; (void)show;
    log_init("launcher");

    GetModuleFileNameW(NULL, g_self_exe, MAX_PATH);
    path_module_dir(NULL, g_self_dir, MAX_PATH);

    const wchar_t *rest = cmdline_skip_arg(GetCommandLineW());
    wchar_t raw[MAX_PATH], exe[MAX_PATH];
    cmdline_first_arg(rest, raw, MAX_PATH);
    const wchar_t *args = cmdline_skip_arg(rest);

    if (wcscmp(raw, L"--nothoyo-dx12-gpus") == 0) return dx12_gpus();
    if (!raw[0]) return fail(L"Nothing to launch. nothoyo.exe expects a game exe.");
    if (!path_to_dos(raw, exe, MAX_PATH)) return fail(L"Couldn't make sense of the path {1}.", raw);
    log_msg("asked to launch %ls", exe);
    // With the prelaunch time in the run log, this shows whether a slow start comes before or after
    // Wine creates the process.
    FILETIME made, other, now;
    if (GetProcessTimes(GetCurrentProcess(), &made, &other, &other, &other)) {
        GetSystemTimeAsFileTime(&now);
        ULARGE_INTEGER a = { .LowPart = made.dwLowDateTime, .HighPart = made.dwHighDateTime };
        ULARGE_INTEGER b = { .LowPart = now.dwLowDateTime, .HighPart = now.dwHighDateTime };
        log_msg("Wine created this process %lus earlier",
                (unsigned long)((b.QuadPart - a.QuadPart) / 10000000ULL));
    }
    update("check");

    // HoYoPlay's Start Game, and Steam's launch picker on a HoYoPlay shortcut, add
    // --nothoyo-game=<biz> to say which installed game to start instead of the launcher.
    static const wchar_t PICK[] = L"--nothoyo-game=";
    wchar_t first[64];
    cmdline_first_arg(args, first, 64);
    if (_wcsnicmp(first, PICK, wcslen(PICK)) == 0) {
        const wchar_t *biz = first + wcslen(PICK);
        wchar_t root[MAX_PATH] = L"";
        if (!hoyoplay_installed_root(root, MAX_PATH)) hoyoplay_root(exe, root, MAX_PATH);
        // Start Game names the game's exe, which can be anywhere. The picker names HoYoPlay's.
        const game_info *game = game_from_exe(exe);
        if (!game || _wcsicmp(game->biz, biz) != 0 || !path_is_file(exe))
            game = game_find_installed(root, biz, exe, MAX_PATH);
        if (!game) {
            const game_info *known = game_from_biz(biz);
            return fail(L"Couldn't find {1} installed.\n\nOpen HoYoPlay and check it's installed there.",
                        known ? game_name(known, root) : biz);
        }

        // Start Game on ZZZ says whether HoYoPlay's Launch with DX12 is ticked.
        static const wchar_t DX12[] = L"--nothoyo-dx12=";
        wchar_t dx12[32];
        cmdline_first_arg(cmdline_skip_arg(args), dx12, 32);
        if (_wcsnicmp(dx12, DX12, wcslen(DX12)) == 0) {
            BOOL on = wcscmp(dx12 + wcslen(DX12), L"on") == 0;
            if (dry_run()) {
                log_msg("dry run, DX12 %hs", on ? "on" : "off");
            } else {
                unix_nothoyo(g_self_dir, "dx12", on ? "on" : "off", NULL);
                int done = on ? offer_dx12(exe) : -1;
                if (done >= 0) return done;
            }
        }
        return hand_off(game, exe, root);
    }

    // Steam's launch picker adds this for Play without Mods. The prelaunch already acted on it,
    // so the game never sees it.
    cmdline_first_arg(args, first, 64);
    if (wcscmp(first, L"--nothoyo-no-mods") == 0) args = cmdline_skip_arg(args);

    const game_info *game = game_from_exe(exe);
    if (game && game->needs_patch) return run_patched(game, exe, args);
    if (game && game->id == GAME_ZZZ) return run_zzz(exe, args);
    if (is_hoyoplay_exe(exe)) return run_hoyoplay(exe, args);
    return run_plain(exe, args);
}
