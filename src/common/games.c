#include "games.h"
#include "paths.h"

#include <wchar.h>

// SR 3.8.0 and up work with the same patcher.
static const game_info GAMES[] = {
    { GAME_HSR,     L"StarRail.exe",        L"Honkai: Star Rail",  TRUE,  "3.8.0" },
    { GAME_GENSHIN, L"GenshinImpact.exe",   L"Genshin Impact",     FALSE, NULL },
    { GAME_GENSHIN, L"YuanShen.exe",        L"Genshin Impact",     FALSE, NULL },
    { GAME_ZZZ,     L"ZenlessZoneZero.exe", L"Zenless Zone Zero",  FALSE, NULL },
};

const game_info *game_from_exe(const wchar_t *path) {
    const wchar_t *name = path_file_name(path);
    for (size_t i = 0; i < sizeof(GAMES) / sizeof(GAMES[0]); i++) {
        if (_wcsicmp(name, GAMES[i].exe) == 0) return &GAMES[i];
    }
    return NULL;
}

BOOL hoyoplay_root(const wchar_t *path, wchar_t *out, size_t out_len) {
    wchar_t dir[MAX_PATH];
    wcsncpy(dir, path, MAX_PATH - 1);
    dir[MAX_PATH - 1] = 0;

    // Walk up until we find a folder that has games\ and config.ini side by side.
    while (path_strip_last(dir)) {
        wchar_t probe[MAX_PATH];
        _snwprintf(probe, MAX_PATH, L"%ls\\games", dir);
        if (!path_is_dir(probe)) continue;
        _snwprintf(probe, MAX_PATH, L"%ls\\config.ini", dir);
        if (!path_is_file(probe)) continue;

        wcsncpy(out, dir, out_len - 1);
        out[out_len - 1] = 0;
        return TRUE;
    }
    return FALSE;
}

BOOL is_hoyoplay_exe(const wchar_t *path) {
    const wchar_t *name = path_file_name(path);
    if (_wcsicmp(name, L"launcher.exe") != 0 && _wcsicmp(name, L"HYP.exe") != 0) return FALSE;

    wchar_t root[MAX_PATH];
    return hoyoplay_root(path, root, MAX_PATH);
}
