// Loaded into HoYoPlay's HYP.exe only. Sends its game launches and DX12 checks through nothoyo.exe,
// swapping pointers rather than code, so it works in ARM64 prefixes too.

#include "cmdline.h"
#include "games.h"
#include "log.h"
#include "paths.h"

#include <psapi.h>
#include <winternl.h>
#include <wchar.h>

typedef BOOL (WINAPI *create_process_w_fn)(LPCWSTR, LPWSTR, LPSECURITY_ATTRIBUTES,
                                           LPSECURITY_ATTRIBUTES, BOOL, DWORD, LPVOID, LPCWSTR,
                                           LPSTARTUPINFOW, LPPROCESS_INFORMATION);
typedef BOOL (WINAPI *create_process_a_fn)(LPCSTR, LPSTR, LPSECURITY_ATTRIBUTES,
                                           LPSECURITY_ATTRIBUTES, BOOL, DWORD, LPVOID, LPCSTR,
                                           LPSTARTUPINFOA, LPPROCESS_INFORMATION);
typedef BOOL (WINAPI *create_process_as_user_w_fn)(HANDLE, LPCWSTR, LPWSTR, LPSECURITY_ATTRIBUTES,
                                                   LPSECURITY_ATTRIBUTES, BOOL, DWORD, LPVOID,
                                                   LPCWSTR, LPSTARTUPINFOW, LPPROCESS_INFORMATION);
typedef FARPROC (WINAPI *get_proc_address_fn)(HMODULE, LPCSTR);
typedef LSTATUS (WINAPI *reg_query_value_ex_w_fn)(HKEY, LPCWSTR, LPDWORD, LPDWORD, LPBYTE, LPDWORD);
typedef LONG (NTAPI *nt_query_key_fn)(HANDLE, int, void *, ULONG, ULONG *);

static HMODULE g_self;
static wchar_t g_launcher[MAX_PATH];

static create_process_w_fn real_create_process_w;
static create_process_a_fn real_create_process_a;
static create_process_as_user_w_fn real_create_process_as_user_w;
static get_proc_address_fn real_get_proc_address;
static reg_query_value_ex_w_fn real_reg_query_value_ex_w;

// Each function's address in both kernel32 and kernelbase, since a module may import either.
typedef struct {
    void *real;
    void *hook;
} swap_t;

static swap_t g_swaps[32];
static int g_nswaps;

// What reroute gives when it couldn't build the command line. The launch is refused, never let through.
static wchar_t g_refused[1];

static void *swap_for(void *addr) {
    for (int i = 0; i < g_nswaps; i++)
        if (g_swaps[i].real == addr) return g_swaps[i].hook;
    return NULL;
}

// If HoYoPlay is starting one of the games, builds the nothoyo.exe command line for it.
// Returns NULL for anything else. The caller frees the result.
static wchar_t *reroute(LPCWSTR app, LPCWSTR cmd, LPCWSTR cwd, DWORD flags) {
    wchar_t exe[MAX_PATH] = L"";
    if (app) wcsncpy(exe, app, MAX_PATH - 1);
    else if (cmd) cmdline_first_arg(cmd, exe, MAX_PATH);

    if (cmd && _wcsicmp(path_file_name(exe), L"HYPWorker.exe") == 0) {
        wchar_t query[32];
        cmdline_first_arg(cmdline_skip_arg(cmd), query, 32);
        if (wcscmp(query, L"dx12_gpu_list") != 0) return NULL;
        wchar_t *out = HeapAlloc(GetProcessHeap(), 0, CMDLINE_MAX * sizeof(wchar_t));
        if (!out) return g_refused;
        _snwprintf(out, CMDLINE_MAX, L"\"%ls\" --nothoyo-dx12-gpus", g_launcher);
        out[CMDLINE_MAX - 1] = 0;
        log_msg("HoYoPlay is checking for DX12, sending it to nothoyo.exe");
        return out;
    }

    const game_info *game = game_from_exe(exe);
    if (!game) return NULL;

    // HoYoPlay passes full paths as far as we've seen, but don't count on it.
    wchar_t full[MAX_PATH] = L"";
    if (cwd && !wcschr(exe, L'\\')) _snwprintf(full, MAX_PATH - 1, L"%ls\\%ls", cwd, exe);
    else GetFullPathNameW(exe, MAX_PATH, full, NULL);

    // The game's own shortcut starts it, so HoYoPlay's arguments for it aren't needed, apart
    // from -use-d3d12, which says whether Launch with DX12 is ticked.
    const wchar_t *dx12 = L"";
    if (game->id == GAME_ZZZ && cmd)
        dx12 = wcsstr(cmd, L"-use-d3d12") ? L" --nothoyo-dx12=on" : L" --nothoyo-dx12=off";
    wchar_t *out = HeapAlloc(GetProcessHeap(), 0, CMDLINE_MAX * sizeof(wchar_t));
    if (!out) return g_refused;
    _snwprintf(out, CMDLINE_MAX, L"\"%ls\" \"%ls\" --nothoyo-game=%ls%ls", g_launcher, full, game->biz, dx12);
    out[CMDLINE_MAX - 1] = 0;
    log_msg("HoYoPlay is starting %ls, sending it through nothoyo.exe (flags 0x%lx)", game->name, flags);
    return out;
}

static BOOL refuse(void) {
    log_msg("out of memory, so a game launch was refused rather than let through unpatched");
    SetLastError(ERROR_NOT_ENOUGH_MEMORY);
    return FALSE;
}

static BOOL WINAPI hook_create_process_w(LPCWSTR app, LPWSTR cmd, LPSECURITY_ATTRIBUTES pa,
                                         LPSECURITY_ATTRIBUTES ta, BOOL inherit, DWORD flags,
                                         LPVOID env, LPCWSTR cwd, LPSTARTUPINFOW si,
                                         LPPROCESS_INFORMATION pi) {
    wchar_t *rerouted = reroute(app, cmd, cwd, flags);
    if (!rerouted) return real_create_process_w(app, cmd, pa, ta, inherit, flags, env, cwd, si, pi);
    if (rerouted == g_refused) return refuse();

    BOOL ok = real_create_process_w(NULL, rerouted, pa, ta, inherit, flags, env, cwd, si, pi);
    if (!ok) log_msg("couldn't start %ls (%lu)", rerouted, GetLastError());
    HeapFree(GetProcessHeap(), 0, rerouted);
    return ok;
}

// Wine's ShellExecuteEx comes through here, skipping CreateProcessW.
static BOOL WINAPI hook_create_process_as_user_w(HANDLE token, LPCWSTR app, LPWSTR cmd,
                                                 LPSECURITY_ATTRIBUTES pa, LPSECURITY_ATTRIBUTES ta,
                                                 BOOL inherit, DWORD flags, LPVOID env, LPCWSTR cwd,
                                                 LPSTARTUPINFOW si, LPPROCESS_INFORMATION pi) {
    wchar_t *rerouted = reroute(app, cmd, cwd, flags);
    if (!rerouted)
        return real_create_process_as_user_w(token, app, cmd, pa, ta, inherit, flags, env, cwd, si, pi);
    if (rerouted == g_refused) return refuse();

    BOOL ok = real_create_process_as_user_w(token, NULL, rerouted, pa, ta, inherit, flags, env, cwd, si, pi);
    if (!ok) log_msg("couldn't start %ls as the user (%lu)", rerouted, GetLastError());
    HeapFree(GetProcessHeap(), 0, rerouted);
    return ok;
}

static wchar_t *widen(const char *s) {
    if (!s) return NULL;
    int n = MultiByteToWideChar(CP_ACP, 0, s, -1, NULL, 0);
    wchar_t *w = n ? HeapAlloc(GetProcessHeap(), 0, n * sizeof(wchar_t)) : NULL;
    if (w) MultiByteToWideChar(CP_ACP, 0, s, -1, w, n);
    return w;
}

// Only here so nothing slips past through the A version.
static BOOL WINAPI hook_create_process_a(LPCSTR app, LPSTR cmd, LPSECURITY_ATTRIBUTES pa,
                                         LPSECURITY_ATTRIBUTES ta, BOOL inherit, DWORD flags,
                                         LPVOID env, LPCSTR cwd, LPSTARTUPINFOA si,
                                         LPPROCESS_INFORMATION pi) {
    wchar_t *wapp = widen(app), *wcmd = widen(cmd), *wcwd = widen(cwd);
    // A string that couldn't be widened can't be checked, so the launch is refused.
    wchar_t *rerouted = (app && !wapp) || (cmd && !wcmd) || (cwd && !wcwd) ? g_refused
                        : reroute(wapp, wcmd, wcwd, flags);

    BOOL ok;
    if (!rerouted) {
        ok = real_create_process_a(app, cmd, pa, ta, inherit, flags, env, cwd, si, pi);
    } else if (rerouted == g_refused) {
        ok = refuse();
    } else {
        // STARTUPINFOA and W are the same shape apart from the three strings. An extended one's
        // attribute list isn't carried over, so nothoyo.exe gets a plain one.
        STARTUPINFOW siw;
        memcpy(&siw, si, sizeof(siw));
        siw.cb = sizeof(siw);
        flags &= ~EXTENDED_STARTUPINFO_PRESENT;
        siw.lpReserved = NULL;
        siw.lpDesktop = widen(si->lpDesktop);
        siw.lpTitle = widen(si->lpTitle);
        ok = real_create_process_w(NULL, rerouted, pa, ta, inherit, flags, env, wcwd, &siw, pi);
        if (!ok) log_msg("couldn't start %ls (%lu)", rerouted, GetLastError());
        HeapFree(GetProcessHeap(), 0, rerouted);
        HeapFree(GetProcessHeap(), 0, siw.lpDesktop);
        HeapFree(GetProcessHeap(), 0, siw.lpTitle);
    }
    HeapFree(GetProcessHeap(), 0, wapp);
    HeapFree(GetProcessHeap(), 0, wcmd);
    HeapFree(GetProcessHeap(), 0, wcwd);
    return ok;
}

// The display adapters' driver keys, where Wine's WMI gets the GPU name HoYoPlay reports.
static BOOL is_gpu_key(HKEY key) {
    static nt_query_key_fn query;
    if (!query) query = (nt_query_key_fn)(void *)GetProcAddress(GetModuleHandleW(L"ntdll.dll"), "NtQueryKey");
    struct { ULONG len; wchar_t name[512]; } info;
    ULONG got;
    if (!query || query(key, 3 /* KeyNameInformation */, &info, sizeof(info) - sizeof(wchar_t), &got) != 0)
        return FALSE;
    info.name[info.len / sizeof(wchar_t)] = 0;
    _wcslwr(info.name);
    return wcsstr(info.name, L"\\control\\class\\{4d36e968-e325-11ce-bfc1-08002be10318}\\") != NULL;
}

// HoYoPlay's server only offers ZZZ's DX12 option for GPUs on its list, so name one that is.
static LSTATUS WINAPI hook_reg_query_value_ex_w(HKEY key, LPCWSTR name, LPDWORD reserved,
                                                LPDWORD type, LPBYTE data, LPDWORD size) {
    const wchar_t *fake = NULL;
    if (name && _wcsicmp(name, L"DriverDesc") == 0) fake = L"" DX12_GPU;
    else if (name && _wcsicmp(name, L"DriverVersion") == 0) fake = L"" DX12_GPU_DRIVER;
    if (!fake || !is_gpu_key(key))
        return real_reg_query_value_ex_w(key, name, reserved, type, data, size);

    static BOOL said;
    if (!said) log_msg("telling HoYoPlay its GPU is %ls", L"" DX12_GPU);
    said = TRUE;

    DWORD need = (DWORD)((wcslen(fake) + 1) * sizeof(wchar_t));
    if (type) *type = REG_SZ;
    if (!size) return data ? ERROR_INVALID_PARAMETER : ERROR_SUCCESS;
    if (data && *size < need) { *size = need; return ERROR_MORE_DATA; }
    if (data) memcpy(data, fake, need);
    *size = need;
    return ERROR_SUCCESS;
}

static FARPROC WINAPI hook_get_proc_address(HMODULE module, LPCSTR name) {
    FARPROC p = real_get_proc_address(module, name);
    void *swap = swap_for((void *)p);
    return swap ? (FARPROC)swap : p;
}

static int patch_module(HMODULE module) {
    if (module == g_self) return 0;

    BYTE *base = (BYTE *)module;
    IMAGE_DOS_HEADER *dos = (IMAGE_DOS_HEADER *)base;
    if (dos->e_magic != IMAGE_DOS_SIGNATURE) return 0;
    IMAGE_NT_HEADERS *nt = (IMAGE_NT_HEADERS *)(base + dos->e_lfanew);
    if (nt->Signature != IMAGE_NT_SIGNATURE) return 0;

    IMAGE_DATA_DIRECTORY dir = nt->OptionalHeader.DataDirectory[IMAGE_DIRECTORY_ENTRY_IMPORT];
    if (!dir.VirtualAddress) return 0;

    int patched = 0;
    IMAGE_IMPORT_DESCRIPTOR *desc = (IMAGE_IMPORT_DESCRIPTOR *)(base + dir.VirtualAddress);
    for (; desc->Name; desc++) {
        for (void **slot = (void **)(base + desc->FirstThunk); *slot; slot++) {
            void *swap = swap_for(*slot);
            if (!swap) continue;

            DWORD old;
            if (!VirtualProtect(slot, sizeof(*slot), PAGE_READWRITE, &old)) continue;
            *slot = swap;
            VirtualProtect(slot, sizeof(*slot), old, &old);
            patched++;
        }
    }
    return patched;
}

static void patch_all_modules(void) {
    HMODULE modules[1024];
    DWORD needed = 0;
    if (!EnumProcessModules(GetCurrentProcess(), modules, sizeof(modules), &needed)) return;

    int count = needed / sizeof(HMODULE), patched = 0;
    if (count > 1024) count = 1024;
    for (int i = 0; i < count; i++) {
        int n = patch_module(modules[i]);
        if (!n) continue;
        wchar_t name[MAX_PATH];
        GetModuleFileNameW(modules[i], name, MAX_PATH);
        log_msg("patched %d import slots in %ls", n, path_file_name(name));
        patched += n;
    }
    log_msg("patched %d import slots across %d modules", patched, count);
}

// DLLs HoYoPlay loads later get patched as they come in.
typedef struct {
    ULONG flags;
    const UNICODE_STRING *full_name;
    const UNICODE_STRING *base_name;
    void *base;
    ULONG size;
} dll_notification_t;

typedef void (CALLBACK *dll_notify_fn)(ULONG reason, const dll_notification_t *data, void *ctx);
typedef LONG (NTAPI *ldr_register_fn)(ULONG flags, dll_notify_fn fn, void *ctx, void **cookie);

static void CALLBACK on_dll_event(ULONG reason, const dll_notification_t *data, void *ctx) {
    (void)ctx;
    if (reason != 1) return;  // LDR_DLL_NOTIFICATION_REASON_LOADED
    int patched = patch_module((HMODULE)data->base);
    if (patched)
        log_msg("patched %d import slots in %.*ls", patched,
                (int)(data->base_name->Length / sizeof(wchar_t)), data->base_name->Buffer);
}

static void add_swap(const char *name, void *hook, void **real_out) {
    HMODULE dlls[] = { GetModuleHandleW(L"kernelbase.dll"), GetModuleHandleW(L"kernel32.dll"),
                       GetModuleHandleW(L"advapi32.dll") };
    for (int i = 0; i < 3; i++) {
        if (!dlls[i]) continue;
        void *real = (void *)GetProcAddress(dlls[i], name);
        if (!real || swap_for(real)) continue;
        if (!*real_out) *real_out = real;
        g_swaps[g_nswaps++] = (swap_t){ real, hook };
    }
}

static void install(void) {
    // nothoyo.exe says where it is when it starts HoYoPlay. Our own folder is only a fallback.
    if (!GetEnvironmentVariableW(L"NOTHOYO_LAUNCHER", g_launcher, MAX_PATH) || !path_is_file(g_launcher)) {
        path_module_dir(g_self, g_launcher, MAX_PATH);
        wcscat(g_launcher, L"\\nothoyo.exe");
    }

    add_swap("CreateProcessW", (void *)hook_create_process_w, (void **)&real_create_process_w);
    add_swap("CreateProcessA", (void *)hook_create_process_a, (void **)&real_create_process_a);
    add_swap("CreateProcessAsUserW", (void *)hook_create_process_as_user_w,
             (void **)&real_create_process_as_user_w);
    add_swap("GetProcAddress", (void *)hook_get_proc_address, (void **)&real_get_proc_address);
    add_swap("RegQueryValueExW", (void *)hook_reg_query_value_ex_w, (void **)&real_reg_query_value_ex_w);

    patch_all_modules();

    ldr_register_fn reg = (ldr_register_fn)(void *)GetProcAddress(GetModuleHandleW(L"ntdll.dll"),
                                                                  "LdrRegisterDllNotification");
    void *cookie;
    if (!reg || reg(0, on_dll_event, NULL, &cookie) != 0)
        log_msg("couldn't watch for new DLLs, only what's loaded now is covered");
}

BOOL WINAPI DllMain(HINSTANCE inst, DWORD reason, LPVOID reserved) {
    (void)reserved;
    if (reason != DLL_PROCESS_ATTACH) return TRUE;

    g_self = inst;
    DisableThreadLibraryCalls(inst);
    log_init("hook");

    // Belt and braces. This should only ever be loaded into HoYoPlay itself.
    wchar_t exe[MAX_PATH];
    GetModuleFileNameW(NULL, exe, MAX_PATH);
    if (!is_hoyoplay_exe(exe)) {
        log_msg("loaded into %ls, which isn't HoYoPlay, staying inactive", exe);
        return TRUE;
    }

    log_msg("loaded into %ls", exe);
    install();
    return TRUE;
}
