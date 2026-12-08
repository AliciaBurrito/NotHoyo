#pragma once

#include <windows.h>

typedef enum {
    GAME_NONE = 0,
    GAME_HSR,
    GAME_GENSHIN,
    GAME_ZZZ,
    GAME_HI3,
    GAME_PETIT,
} game_id;

typedef struct {
    game_id id;
    const wchar_t *biz;          // Hoyo's own short name, what --nothoyo-game takes
    const wchar_t *exe;          // file name only
    const wchar_t *name;
    const wchar_t *name_cn;      // the name China's HoYoPlay shows
    BOOL needs_patch;
    const char *min_version;     // oldest game_version we're happy to launch, NULL for any
} game_info;

// The GPU HoYoPlay and ZZZ are told they have. ZZZ only offers DLSS and frame gen for one like it.
#define DX12_GPU "NVIDIA GeForce RTX 4090"
// The oldest NVIDIA driver HoYoverse asks for with DX12.
#define DX12_GPU_DRIVER "32.0.15.9186"

// Matches on the file name of a path, case-insensitive. NULL if it isn't one of ours.
const game_info *game_from_exe(const wchar_t *path);

// The game HoYoPlay knows by this short name, e.g. hkrpg. NULL if it isn't one of ours.
const game_info *game_from_biz(const wchar_t *biz);

// The game's name as its HoYoPlay shows it, going by the config.ini in dir.
const wchar_t *game_name(const game_info *game, const wchar_t *dir);

// HoYoPlay's own launcher, either the launcher.exe stub or HYP.exe in a version folder.
BOOL is_hoyoplay_exe(const wchar_t *path);

// The HoYoPlay install folder (the one with launcher.exe in it) for a path inside it.
BOOL hoyoplay_root(const wchar_t *path, wchar_t *out, size_t out_len);

// The HoYoPlay install folder from HoYoPlay's own registry key, in its prefix.
BOOL hoyoplay_installed_root(wchar_t *out, size_t out_len);

// Finds the exe of an installed game by its biz name, in the folder HoYoPlay's registry gives.
// Only without HoYoPlay's registry does it look under root\games\<any folder>\. root can be NULL.
const game_info *game_find_installed(const wchar_t *root, const wchar_t *biz, wchar_t *out,
                                     size_t out_len);
