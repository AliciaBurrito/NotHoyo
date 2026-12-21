// Checks the small helpers in src/common, and the frame rate rewrite. Built and run under Wine by tests/run.sh.

#include <stdio.h>
#include <wchar.h>

#include <string.h>

#include "cmdline.h"
#include "fps.h"
#include "games.h"
#include "paths.h"

static int fails;

static void check(const char *what, int ok) {
    if (!ok) {
        printf("FAIL: %s\n", what);
        fails++;
    }
}

int wmain(void) {
    check("3.8.0 = 3.8.0", version_compare("3.8.0", "3.8.0") == 0);
    check("3.10.0 > 3.8.0", version_compare("3.10.0", "3.8.0") > 0);
    check("3.7.9 < 3.8.0", version_compare("3.7.9", "3.8.0") < 0);
    check("4.0 > 3.8.0", version_compare("4.0", "3.8.0") > 0);
    check("3.8 = 3.8.0", version_compare("3.8", "3.8.0") == 0);
    check("3.8.0.1 > 3.8.0", version_compare("3.8.0.1", "3.8.0") > 0);
    check("a suffix stops the comparison", version_compare("3.8.0-beta", "3.8.0") == 0);

    wchar_t arg[MAX_PATH];
    const wchar_t *line = L"  \"C:\\Program Files\\Game\\Game.exe\"  -a \"b c\"";
    cmdline_first_arg(line, arg, MAX_PATH);
    check("first argument, quotes dropped", !wcscmp(arg, L"C:\\Program Files\\Game\\Game.exe"));
    check("the rest", !wcscmp(cmdline_skip_arg(line), L"-a \"b c\""));
    cmdline_first_arg(L"plain.exe -x", arg, MAX_PATH);
    check("an unquoted first argument", !wcscmp(arg, L"plain.exe"));
    check("a line with one argument", !*cmdline_skip_arg(L"\"only.exe\""));
    cmdline_first_arg(L"\"long name.exe\"", arg, 5);
    check("a first argument cut to fit", !wcscmp(arg, L"long"));

    const game_info *g = game_from_exe(L"C:\\x\\starrail.EXE");
    check("a game by its exe, any case", g && g->id == GAME_HSR);
    check("not a game", !game_from_exe(L"C:\\x\\launcher.exe"));

    // China's install says so in its config.ini. YuanShen.exe is only ever China's.
    wchar_t dir[MAX_PATH];
    GetTempPathW(MAX_PATH, dir);
    wcscat(dir, L"nothoyo-unit");
    CreateDirectoryW(dir, NULL);
    wchar_t ini[MAX_PATH];
    _snwprintf(ini, MAX_PATH, L"%ls\\config.ini", dir);
    const game_info *zzz = game_from_exe(L"ZenlessZoneZero.exe");
    WritePrivateProfileStringW(L"General", L"cps", L"hyp_hoyoverse", ini);
    check("a global game by its own name", !wcscmp(game_name(zzz, dir), L"Zenless Zone Zero"));
    WritePrivateProfileStringW(L"General", L"cps", L"hyp_mihoyo", ini);
    check("a China game by China's name", !wcscmp(game_name(zzz, dir), L"绝区零"));
    DeleteFileW(ini);
    RemoveDirectoryW(dir);
    check("YuanShen.exe by China's name", !wcscmp(game_name(game_from_exe(L"YuanShen.exe"), dir), L"原神"));

    // Star Rail's frame rate. Nothing ends the JSON, so it's only read within the value.
    {
        static const char json[] = "{\"FPS\":60,\"VSync\":true}";
        BYTE out[64];
        DWORD len = 0;
        int old = 0;
        check("a frame rate is rewritten",
              fps_rewrite((const BYTE *)json, sizeof(json) - 1, 120, out, &len, &old) && old == 60
              && len == sizeof(json) && !memcmp(out, "{\"FPS\":120,\"VSync\":true}", len));
        static const char tail[] = "{\"FPS\":45";
        check("one at the very end",
              fps_rewrite((const BYTE *)tail, sizeof(tail) - 1, 120, out, &len, &old) && old == 45
              && len == sizeof(tail) && !memcmp(out, "{\"FPS\":120", len));
        static const char none[] = "{\"FPS\":\"x\"}";
        check("not one without a number", !fps_rewrite((const BYTE *)none, sizeof(none) - 1, 120, out, &len, &old));
        static const char missing[] = "{\"VSync\":true}";
        check("nor one without the field",
              !fps_rewrite((const BYTE *)missing, sizeof(missing) - 1, 120, out, &len, &old));
    }

    if (!fails) printf("unit: all checks passed\n");
    return fails;
}
