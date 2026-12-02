// Star Rail stores its graphics settings, frame rate included, as JSON in the registry once
// they're saved in game. Changing the number there works with any graphics backend.

#include "fps.h"
#include "log.h"

#include <stdio.h>
#include <stdlib.h>
#include <string.h>

typedef struct {
    game_id game;
    const wchar_t *env;          // the plugin row's key, holding the frame rate when it's on
    const wchar_t *keys[2];      // under HKCU, global then China
    const wchar_t *value;
} fps_setting;

static const fps_setting SETTINGS[] = {
    { GAME_HSR, L"NOTPROTON_NOTHOYO_STARRAIL_FPS",
      { L"Software\\Cognosphere\\Star Rail", L"Software\\miHoYo\\崩坏：星穹铁道" },
      L"GraphicsSettings_Model_h2986158309" },
};

// Rewrites "FPS":<n> in place. FALSE if the JSON has no such field.
static BOOL set_fps(BYTE *in, DWORD len, int fps, BYTE *out, DWORD *out_len, int *old) {
    static const char field[] = "\"FPS\":";
    const size_t flen = sizeof(field) - 1;
    for (DWORD i = 0; i + flen < len; i++) {
        if (memcmp(in + i, field, flen) != 0) continue;
        DWORD start = i + (DWORD)flen, end = start;
        while (end < len && in[end] >= '0' && in[end] <= '9') end++;
        if (end == start) return FALSE;
        *old = atoi((const char *)in + start);
        char num[16];
        int n = snprintf(num, sizeof(num), "%d", fps);
        memcpy(out, in, start);
        memcpy(out + start, num, (size_t)n);
        memcpy(out + start + n, in + end, len - end);
        *out_len = start + (DWORD)n + (len - end);
        return TRUE;
    }
    return FALSE;
}

static void apply_key(const wchar_t *key, const wchar_t *value, int fps) {
    HKEY h;
    if (RegOpenKeyExW(HKEY_CURRENT_USER, key, 0, KEY_QUERY_VALUE | KEY_SET_VALUE, &h) != ERROR_SUCCESS)
        return;

    DWORD type = 0, len = 0;
    if (RegQueryValueExW(h, value, NULL, &type, NULL, &len) != ERROR_SUCCESS || type != REG_BINARY) {
        log_msg("%ls has no saved graphics settings yet, so the frame rate is left alone", key);
        RegCloseKey(h);
        return;
    }
    BYTE *in = malloc(len), *out = malloc(len + 16);
    DWORD out_len = 0;
    int old = 0;
    if (in && out && RegQueryValueExW(h, value, NULL, &type, in, &len) == ERROR_SUCCESS
        && set_fps(in, len, fps, out, &out_len, &old)) {
        if (old == fps)
            log_msg("%ls already runs at %d fps", key, fps);
        else if (RegSetValueExW(h, value, 0, REG_BINARY, out, out_len) == ERROR_SUCCESS)
            log_msg("%ls frame rate %d -> %d", key, old, fps);
        else
            log_msg("couldn't save the frame rate in %ls", key);
    } else {
        log_msg("%ls graphics settings have no frame rate, left alone", key);
    }
    free(in);
    free(out);
    RegCloseKey(h);
}

void fps_apply(const game_info *game) {
    for (size_t i = 0; i < sizeof(SETTINGS) / sizeof(SETTINGS[0]); i++) {
        const fps_setting *s = &SETTINGS[i];
        if (s->game != game->id) continue;

        wchar_t want[16];
        DWORD n = GetEnvironmentVariableW(s->env, want, 16);
        int fps = n && n < 16 ? _wtoi(want) : 0;
        if (fps <= 0 || fps > 1000) return;
        for (int k = 0; k < 2; k++) apply_key(s->keys[k], s->value, fps);
    }
}
