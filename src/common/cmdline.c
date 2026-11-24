#include "cmdline.h"

static BOOL is_space(wchar_t c) { return c == L' ' || c == L'\t'; }

const wchar_t *cmdline_skip_arg(const wchar_t *p) {
    BOOL quoted = FALSE;
    while (is_space(*p)) p++;
    for (; *p; p++) {
        if (*p == L'"') quoted = !quoted;
        else if (!quoted && is_space(*p)) break;
    }
    while (is_space(*p)) p++;
    return p;
}

void cmdline_first_arg(const wchar_t *p, wchar_t *out, size_t out_len) {
    BOOL quoted = FALSE;
    size_t n = 0;
    while (is_space(*p)) p++;
    for (; *p && n + 1 < out_len; p++) {
        if (*p == L'"') quoted = !quoted;
        else if (!quoted && is_space(*p)) break;
        else out[n++] = *p;
    }
    out[n] = 0;
}
