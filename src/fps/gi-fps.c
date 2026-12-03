// nothoyo-gi-fps.exe <fps>
//
// Raises Genshin Impact's frame rate limit. It runs next to the game, never in front of it: it
// waits for the game, finds the one value the game keeps its limit in and writes the new limit
// there. It never changes the game's code or loads anything into it, and gives up rather than
// guess when the game isn't laid out as expected.

#include "log.h"

#include <windows.h>
#include <tlhelp32.h>
#include <stdlib.h>
#include <wchar.h>

static const wchar_t *EXES[] = { L"GenshinImpact.exe", L"YuanShen.exe" };

// How long the game's own limit has to stay the same before it's replaced.
#define SETTLE_SECONDS 5

// The limits the game sets itself. Anything else there means it isn't the limit.
static BOOL game_limit(int v) {
    return v == 30 || v == 45 || v == 60;
}

static DWORD find_game(wchar_t *exe) {
    HANDLE snap = CreateToolhelp32Snapshot(TH32CS_SNAPPROCESS, 0);
    if (snap == INVALID_HANDLE_VALUE) return 0;
    PROCESSENTRY32W pe = { .dwSize = sizeof(pe) };
    DWORD pid = 0;
    for (BOOL ok = Process32FirstW(snap, &pe); ok && !pid; ok = Process32NextW(snap, &pe))
        for (int i = 0; i < 2; i++)
            if (_wcsicmp(pe.szExeFile, EXES[i]) == 0) {
                pid = pe.th32ProcessID;
                wcscpy(exe, EXES[i]);
            }
    CloseHandle(snap);
    return pid;
}

static BOOL find_module(DWORD pid, const wchar_t *exe, BYTE **base, DWORD *size) {
    HANDLE snap = CreateToolhelp32Snapshot(TH32CS_SNAPMODULE, pid);
    if (snap == INVALID_HANDLE_VALUE) return FALSE;
    MODULEENTRY32W me = { .dwSize = sizeof(me) };
    BOOL found = FALSE;
    for (BOOL ok = Module32FirstW(snap, &me); ok && !found; ok = Module32NextW(snap, &me))
        if (_wcsicmp(me.szModule, exe) == 0) {
            *base = me.modBaseAddr;
            *size = me.modBaseSize;
            found = TRUE;
        }
    CloseHandle(snap);
    return found;
}

static BOOL read_at(HANDLE p, const BYTE *addr, void *buf, SIZE_T len) {
    SIZE_T got = 0;
    return ReadProcessMemory(p, addr, buf, len, &got) && got == len;
}

static INT32 rel32(const BYTE *b) {
    return (INT32)(b[0] | b[1] << 8 | b[2] << 16 | (UINT32)b[3] << 24);
}

// The game sets its limit with "mov ecx, 60" and a call to a function that stores ecx in a
// global, "mov [rip+x], ecx", sometimes behind a jump or two. Returns where that global is if
// exactly one such place turns up, holding one of the game's own limits.
static BYTE *find_limit(HANDLE p, BYTE *base, DWORD size) {
    IMAGE_DOS_HEADER dos;
    IMAGE_NT_HEADERS64 nt;
    if (!read_at(p, base, &dos, sizeof(dos)) || dos.e_magic != IMAGE_DOS_SIGNATURE) return NULL;
    if (!read_at(p, base + dos.e_lfanew, &nt, sizeof(nt)) || nt.Signature != IMAGE_NT_SIGNATURE)
        return NULL;

    BYTE *found = NULL;
    int count = 0;
    BYTE *sections = base + dos.e_lfanew + offsetof(IMAGE_NT_HEADERS64, OptionalHeader) +
                     nt.FileHeader.SizeOfOptionalHeader;
    for (int s = 0; s < nt.FileHeader.NumberOfSections && count <= 1; s++) {
        IMAGE_SECTION_HEADER sh;
        if (!read_at(p, sections + s * sizeof(sh), &sh, sizeof(sh))) return NULL;
        DWORD len = sh.Misc.VirtualSize;
        if (!(sh.Characteristics & IMAGE_SCN_MEM_EXECUTE) || !len || sh.VirtualAddress + len > size)
            continue;
        BYTE *code = HeapAlloc(GetProcessHeap(), 0, len);
        if (!code) return NULL;
        if (!read_at(p, base + sh.VirtualAddress, code, len)) {
            HeapFree(GetProcessHeap(), 0, code);
            continue;
        }

        static const BYTE mov60[] = { 0xB9, 0x3C, 0x00, 0x00, 0x00, 0xE8 };
        for (DWORD i = 0; i + 10 <= len && count <= 1; i++) {
            if (memcmp(code + i, mov60, sizeof(mov60)) != 0) continue;
            BYTE *at = base + sh.VirtualAddress + i + 10 + rel32(code + i + 6);

            // Follow plain jumps to the function itself.
            BYTE insn[6];
            BOOL ok = FALSE;
            for (int hops = 0; hops < 8; hops++) {
                ok = at >= base && at + 6 <= base + size && read_at(p, at, insn, 6);
                if (!ok || (insn[0] != 0xE9 && insn[0] != 0xEB)) break;
                at += insn[0] == 0xE9 ? 5 + rel32(insn + 1) : 2 + (INT8)insn[1];
            }
            if (!ok || insn[0] != 0x89 || insn[1] != 0x0D) continue;

            BYTE *var = at + 6 + rel32(insn + 2);
            int value = 0;
            if (var < base || var + 4 > base + size || !read_at(p, var, &value, 4) ||
                !game_limit(value) || var == found)
                continue;
            found = var;
            count++;
        }
        HeapFree(GetProcessHeap(), 0, code);
    }
    if (count > 1) log_msg("found more than one place that could be the limit, so left it alone");
    return count == 1 ? found : NULL;
}

int WINAPI wWinMain(HINSTANCE inst, HINSTANCE prev, LPWSTR unused, int show) {
    (void)inst; (void)prev; (void)unused; (void)show;
    log_init("gi-fps");

    int target = __argc > 1 ? _wtoi(__wargv[1]) : 0;
    if (target <= 60 || target > 360) {
        log_msg("expected a frame rate above 60 and up to 360");
        return 2;
    }

    // Started just before the game, so give it a while to show up.
    wchar_t exe[MAX_PATH];
    DWORD pid = 0;
    for (int i = 0; i < 240 && !(pid = find_game(exe)); i++) Sleep(500);
    if (!pid) {
        log_msg("the game didn't start");
        return 1;
    }

    // Only what reading and writing one value needs.
    HANDLE p = OpenProcess(PROCESS_VM_READ | PROCESS_VM_WRITE | PROCESS_VM_OPERATION |
                           PROCESS_QUERY_LIMITED_INFORMATION | SYNCHRONIZE, FALSE, pid);
    if (!p) {
        log_msg("couldn't open %ls (error %lu)", exe, GetLastError());
        return 1;
    }

    // The game's code is only readable once it has finished loading, so keep looking a while.
    BYTE *base = NULL, *limit = NULL;
    DWORD size = 0;
    for (int i = 0; i < 60 && !limit && WaitForSingleObject(p, 2000) == WAIT_TIMEOUT; i++)
        if (base || find_module(pid, exe, &base, &size)) limit = find_limit(p, base, size);
    if (!limit) {
        log_msg("couldn't find %ls's frame rate limit, so it was left as it is", exe);
        CloseHandle(p);
        return 1;
    }
    log_msg("found %ls's frame rate limit, raising it to %d", exe, target);

    // The game sets its limit again when its settings change, so put ours back each time. Writing
    // while it's still applying them can crash it, so wait until the limit has stayed put a while.
    int last = 0, steady = 0;
    do {
        int value = 0;
        if (!read_at(p, limit, &value, 4)) break;
        steady = value == last ? steady + 1 : 0;
        last = value;
        if (value != target && game_limit(value) && steady >= SETTLE_SECONDS) {
            SIZE_T put = 0;
            if (!WriteProcessMemory(p, limit, &target, 4, &put) || put != 4) break;
            log_msg("limit was %d, now %d", value, target);
            last = target;
        }
    } while (WaitForSingleObject(p, 1000) == WAIT_TIMEOUT);

    log_msg("the game has closed");
    CloseHandle(p);
    return 0;
}
