#include "paths.h"

#include <stdlib.h>
#include <wchar.h>

const wchar_t *path_file_name(const wchar_t *path) {
    const wchar_t *name = path;
    for (const wchar_t *p = path; *p; p++) {
        if (*p == L'\\' || *p == L'/') name = p + 1;
    }
    return name;
}

BOOL path_strip_last(wchar_t *path) {
    wchar_t *slash = wcsrchr(path, L'\\');
    if (!slash || slash == path) return FALSE;
    // Don't cut "C:\" down to "C:".
    if (slash == path + 2 && path[1] == L':') return FALSE;
    *slash = 0;
    return TRUE;
}

BOOL path_is_dir(const wchar_t *path) {
    DWORD attrs = GetFileAttributesW(path);
    return attrs != INVALID_FILE_ATTRIBUTES && (attrs & FILE_ATTRIBUTE_DIRECTORY);
}

BOOL path_is_file(const wchar_t *path) {
    DWORD attrs = GetFileAttributesW(path);
    return attrs != INVALID_FILE_ATTRIBUTES && !(attrs & FILE_ATTRIBUTE_DIRECTORY);
}

BOOL path_is_under(const wchar_t *path, const wchar_t *dir) {
    size_t len = wcslen(dir);
    if (_wcsnicmp(path, dir, len) != 0) return FALSE;
    return path[len] == 0 || path[len] == L'\\';
}

BOOL path_to_dos(const wchar_t *in, wchar_t *out, size_t out_len) {
    if (in[0] != L'/') {
        wcsncpy(out, in, out_len - 1);
        out[out_len - 1] = 0;
        return TRUE;
    }

    // Wine-only export, looked up at runtime so we still load on anything else.
    typedef WCHAR *(CDECL *dos_name_fn)(const char *);
    dos_name_fn to_dos = (dos_name_fn)(void *)GetProcAddress(GetModuleHandleW(L"kernel32.dll"),
                                                             "wine_get_dos_file_name");
    if (!to_dos) return FALSE;

    char unix_path[MAX_PATH * 3];
    if (!WideCharToMultiByte(CP_UTF8, 0, in, -1, unix_path, sizeof(unix_path), NULL, NULL))
        return FALSE;

    WCHAR *dos = to_dos(unix_path);
    if (!dos) return FALSE;
    wcsncpy(out, dos, out_len - 1);
    out[out_len - 1] = 0;
    HeapFree(GetProcessHeap(), 0, dos);
    return TRUE;
}

void path_module_dir(HMODULE module, wchar_t *out, size_t out_len) {
    wchar_t path[MAX_PATH];
    GetModuleFileNameW(module, path, MAX_PATH);
    path[MAX_PATH - 1] = 0;

    // NotProton loads plugin DLLs by their Unix path, and Wine then names them "unix/Users/...",
    // with or without a "\\?\" in front. Turn that back into a normal Windows path.
    const wchar_t *unix_path = path;
    if (wcsncmp(unix_path, L"\\\\?\\", 4) == 0) unix_path += 4;
    if (_wcsnicmp(unix_path, L"unix/", 5) == 0 && path_to_dos(unix_path + 4, out, out_len)) {
        path_strip_last(out);
        return;
    }
    wcsncpy(out, path, out_len - 1);
    out[out_len - 1] = 0;
    path_strip_last(out);
}

int version_compare(const char *a, const char *b) {
    while (*a || *b) {
        long x = strtol(a, (char **)&a, 10);
        long y = strtol(b, (char **)&b, 10);
        if (x != y) return x < y ? -1 : 1;
        if (*a == '.') a++;
        if (*b == '.') b++;
        if (!*a && !*b) break;
        // Anything that isn't digits or dots ends the comparison.
        if ((*a && (*a < '0' || *a > '9')) || (*b && (*b < '0' || *b > '9'))) break;
    }
    return 0;
}
