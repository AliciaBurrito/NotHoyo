#include "games.h"
#include "paths.h"

#include <wchar.h>

// SR 3.8.0 and up work with the same patcher.
static const game_info GAMES[] = {
    { GAME_HSR,     L"hkrpg", L"StarRail.exe",        L"Honkai: Star Rail", L"崩坏：星穹铁道", TRUE,  "3.8.0" },
    { GAME_GENSHIN, L"hk4e",  L"GenshinImpact.exe",   L"Genshin Impact",    L"原神", FALSE, NULL },
    { GAME_GENSHIN, L"hk4e",  L"YuanShen.exe",        L"Genshin Impact",    L"原神", FALSE, NULL },
    { GAME_ZZZ,     L"nap",   L"ZenlessZoneZero.exe", L"Zenless Zone Zero", L"绝区零", FALSE, NULL },
    { GAME_HI3,     L"bh3",   L"BH3.exe",             L"Honkai Impact 3rd", L"崩坏3", FALSE, NULL },
    { GAME_PETIT,   L"hyg",   L"PetitPlanet.exe",     L"Petit Planet",      L"星布谷地", FALSE, NULL },
};

const game_info *game_from_exe(const wchar_t *path) {
    const wchar_t *name = path_file_name(path);
    for (size_t i = 0; i < sizeof(GAMES) / sizeof(GAMES[0]); i++) {
        if (_wcsicmp(name, GAMES[i].exe) == 0) return &GAMES[i];
    }
    return NULL;
}

const wchar_t *game_name(const game_info *game, const wchar_t *dir) {
    wchar_t ini[MAX_PATH], cps[32];
    _snwprintf(ini, MAX_PATH, L"%ls\\config.ini", dir);
    GetPrivateProfileStringW(L"General", L"cps", L"", cps, 32, ini);
    BOOL china = _wcsicmp(game->exe, L"YuanShen.exe") == 0 || wcscmp(cps, L"hyp_mihoyo") == 0;
    return china ? game->name_cn : game->name;
}

const game_info *game_from_biz(const wchar_t *biz) {
    for (size_t i = 0; i < sizeof(GAMES) / sizeof(GAMES[0]); i++) {
        if (_wcsicmp(biz, GAMES[i].biz) == 0) return &GAMES[i];
    }
    return NULL;
}

BOOL hoyoplay_root(const wchar_t *path, wchar_t *out, size_t out_len) {
    wchar_t dir[MAX_PATH];
    wcsncpy(dir, path, MAX_PATH - 1);
    dir[MAX_PATH - 1] = 0;

    // Walk up until we find a folder with launcher.exe and config.ini side by side. games\ is
    // only there when a game was installed into it.
    while (path_strip_last(dir)) {
        wchar_t probe[MAX_PATH];
        _snwprintf(probe, MAX_PATH, L"%ls\\launcher.exe", dir);
        if (!path_is_file(probe)) continue;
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

// HoYoPlay keeps its own folder and each game's in the registry: global under Cognosphere 1_0,
// China under miHoYo 1_1.
static const wchar_t *HYP_KEYS[] = {
    L"Software\\Cognosphere\\HYP\\1_0", L"Software\\miHoYo\\HYP\\1_1",
    L"Software\\Cognosphere\\HYP\\1_1", L"Software\\miHoYo\\HYP\\1_0",
};
#define HYP_KEY_COUNT (sizeof(HYP_KEYS) / sizeof(HYP_KEYS[0]))

static BOOL reg_folder(const wchar_t *key, const wchar_t *value, wchar_t *out, size_t out_len) {
    DWORD len = (DWORD)(out_len * sizeof(wchar_t));
    if (RegGetValueW(HKEY_CURRENT_USER, key, value, RRF_RT_REG_SZ, NULL, out, &len) != ERROR_SUCCESS)
        return FALSE;
    for (wchar_t *p = out; *p; p++)
        if (*p == L'/') *p = L'\\';
    size_t n = wcslen(out);
    while (n > 3 && out[n - 1] == L'\\') out[--n] = 0;
    return n > 0 && path_is_dir(out);
}

BOOL hoyoplay_installed_root(wchar_t *out, size_t out_len) {
    for (size_t k = 0; k < HYP_KEY_COUNT; k++)
        if (reg_folder(HYP_KEYS[k], L"InstallPath", out, out_len)) return TRUE;
    return FALSE;
}

// The folder HoYoPlay installed a game to, from its key for that game, e.g. hk4e_global. Sets *known
// when HoYoPlay's registry is there at all, since then it has the final say on what's installed.
static const game_info *game_from_registry(const wchar_t *biz, wchar_t *out, size_t out_len,
                                           BOOL *known) {
    *known = FALSE;
    for (size_t k = 0; k < HYP_KEY_COUNT; k++) {
        HKEY h;
        if (RegOpenKeyExW(HKEY_CURRENT_USER, HYP_KEYS[k], 0, KEY_READ, &h) != ERROR_SUCCESS) continue;
        *known = TRUE;
        wchar_t name[128], key[256], dir[MAX_PATH];
        size_t blen = wcslen(biz);
        for (DWORD i = 0, n = 128; RegEnumKeyExW(h, i, name, &n, NULL, NULL, NULL, NULL) == ERROR_SUCCESS;
             i++, n = 128) {
            if (_wcsnicmp(name, biz, blen) != 0 || name[blen] != L'_') continue;
            _snwprintf(key, 256, L"%ls\\%ls", HYP_KEYS[k], name);
            if (!reg_folder(key, L"GameInstallPath", dir, MAX_PATH)) continue;
            for (size_t g = 0; g < sizeof(GAMES) / sizeof(GAMES[0]); g++) {
                if (_wcsicmp(GAMES[g].biz, biz) != 0) continue;
                _snwprintf(out, out_len, L"%ls\\%ls", dir, GAMES[g].exe);
                if (path_is_file(out)) {
                    RegCloseKey(h);
                    return &GAMES[g];
                }
            }
        }
        RegCloseKey(h);
    }
    return NULL;
}

const game_info *game_find_installed(const wchar_t *root, const wchar_t *biz, wchar_t *out,
                                     size_t out_len) {
    BOOL known;
    const game_info *found = game_from_registry(biz, out, out_len, &known);
    if (found || known || !root || !root[0]) return found;

    // Folder names differ between regions and versions, so look in all of them.
    wchar_t pattern[MAX_PATH];
    _snwprintf(pattern, MAX_PATH, L"%ls\\games\\*", root);
    WIN32_FIND_DATAW fd;
    HANDLE h = FindFirstFileW(pattern, &fd);
    if (h == INVALID_HANDLE_VALUE) return NULL;

    do {
        if (!(fd.dwFileAttributes & FILE_ATTRIBUTE_DIRECTORY) || fd.cFileName[0] == L'.') continue;
        for (size_t i = 0; !found && i < sizeof(GAMES) / sizeof(GAMES[0]); i++) {
            if (_wcsicmp(GAMES[i].biz, biz) != 0) continue;
            _snwprintf(out, out_len, L"%ls\\games\\%ls\\%ls", root, fd.cFileName, GAMES[i].exe);
            if (path_is_file(out)) found = &GAMES[i];
        }
    } while (!found && FindNextFileW(h, &fd));
    FindClose(h);
    return found;
}
