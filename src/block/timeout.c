// Genshin, Zenless Zone Zero and Petit Planet give their first server requests one second, too short
// on a slow connection, and then turn to a kernel driver Wine can't load. This gives them a minute.
#include "timeout.h"

#include <mach/mach.h>
#include <mach/mach_vm.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <strings.h>
#include <sys/mman.h>
#include <sys/time.h>

#define CURL_MAGIC 0xC0DEDBADu // curl's marker at the start of each of its connections
#define TIMEOUTS 0x2f8         // where this game's curl keeps the timeout and connect timeout
#define GAME_TIMEOUT 1000
#define NEW_TIMEOUT 60000
#define MOST 4
#define TRIES 6

// Each game's first server, with the option that turns the fix on for it.
static const struct {
    const char *host, *option;
} kGames[] = {
    { "dispatchosglobal.yuanshen.com", "NOTPROTON_NOTHOYO_GENSHIN_TIMEOUT" },
    { "dispatchcnglobal.yuanshen.com", "NOTPROTON_NOTHOYO_GENSHIN_TIMEOUT" },
    { "globaldp-prod-os01.zenlesszonezero.com", "NOTPROTON_NOTHOYO_ZENLESS_TIMEOUT" },
    { "globaldp-prod-cn01.juequling.com", "NOTPROTON_NOTHOYO_ZENLESS_TIMEOUT" },
    { "prod-global-os-dp0001.hygxbgd.com", "NOTPROTON_NOTHOYO_PETITPLANET_TIMEOUT" },
    { "prod-global-cn-dp0001.hygxbgd.com", "NOTPROTON_NOTHOYO_PETITPLANET_TIMEOUT" },
#ifdef BLOCK_TEST_HOST
    { BLOCK_TEST_HOST, "NOTPROTON_NOTHOYO_ZENLESS_TIMEOUT" },
#endif
};

static int same_host(const char *name, const char *host) {
    size_t n = strlen(name);
    if (n && name[n - 1] == '.') n--;
    return strlen(host) == n && strncasecmp(host, name, n) == 0;
}

// Only curl's own connections, still holding the game's one second, are changed.
static int ours(const uint32_t *v) {
    return v[0] == CURL_MAGIC && v[TIMEOUTS / 4] == GAME_TIMEOUT &&
           (v[TIMEOUTS / 4 + 1] == GAME_TIMEOUT || v[TIMEOUTS / 4 + 1] == 0);
}

// Works on copies, so memory the game frees meanwhile is just skipped.
static int find(mach_vm_address_t *found, int *regions, unsigned long long *bytes) {
    enum { CHUNK = 1 << 20 };
    // The copies are tagged, so the search skips over them.
    uint8_t *buf = mmap(NULL, CHUNK, PROT_READ | PROT_WRITE, MAP_ANON | MAP_PRIVATE,
                        VM_MAKE_TAG(VM_MEMORY_APPLICATION_SPECIFIC_1), 0);
    if (buf == MAP_FAILED) return 0;
    int n = 0;
    mach_vm_address_t addr = 0;
    mach_vm_size_t size = 0;
    natural_t depth = 0;
    for (;;) {
        vm_region_submap_info_data_64_t info;
        mach_msg_type_number_t count = VM_REGION_SUBMAP_INFO_COUNT_64;
        if (mach_vm_region_recurse(mach_task_self(), &addr, &size, &depth, (vm_region_recurse_info_t)&info,
                                   &count) != KERN_SUCCESS)
            break;
        if (info.is_submap) { depth++; continue; }
        // Windows memory in Wine is plain, untagged and private, unlike macOS's own allocations.
        if (info.protection == (VM_PROT_READ | VM_PROT_WRITE) && info.user_tag == 0 && info.pages_resident &&
            info.share_mode == SM_PRIVATE) {
            (*regions)++;
            for (mach_vm_size_t at = 0; at < size; at += CHUNK - TIMEOUTS - 8) {
                mach_vm_size_t want = size - at < CHUNK ? size - at : CHUNK, got = 0;
                if (mach_vm_read_overwrite(mach_task_self(), addr + at, want, (mach_vm_address_t)buf, &got) !=
                    KERN_SUCCESS)
                    break;
                *bytes += got;
                for (mach_vm_size_t i = 0; i + TIMEOUTS + 8 <= got; i += 16)
                    if (ours((const uint32_t *)(buf + i))) {
                        // Chunks overlap, so the last one found can turn up again.
                        mach_vm_address_t a = addr + at + i;
                        if (n && found[n - 1] == a) continue;
                        if (n == MOST) { munmap(buf, CHUNK); return MOST + 1; }
                        found[n++] = a;
                    }
                if (want < CHUNK) break;
            }
        }
        addr += size;
    }
    munmap(buf, CHUNK);
    return n;
}

// Checks each connection again just before changing it, and changes only the one-second values.
static int raise_timeouts(mach_vm_address_t a) {
    uint32_t v[TIMEOUTS / 4 + 2];
    mach_vm_size_t got = 0;
    if (mach_vm_read_overwrite(mach_task_self(), a, sizeof(v), (mach_vm_address_t)v, &got) != KERN_SUCCESS ||
        got != sizeof(v) || !ours(v))
        return 0;
    uint32_t t[2] = { NEW_TIMEOUT, v[TIMEOUTS / 4 + 1] ? NEW_TIMEOUT : 0 };
    return mach_vm_write(mach_task_self(), a + TIMEOUTS, (vm_offset_t)t, sizeof(t)) == KERN_SUCCESS;
}

void timeout_fix(const char *node) {
    static int tries;
    if (!node) return;
    const char *on = NULL;
    for (size_t i = 0; i < sizeof(kGames) / sizeof(kGames[0]) && !on; i++)
        if (same_host(node, kGames[i].host)) on = getenv(kGames[i].option);
    // Petit Planet looks its server up a few times before the connections exist.
    if (!on || strcmp(on, "1") != 0 || __atomic_fetch_add(&tries, 1, __ATOMIC_RELAXED) >= TRIES) return;
    struct timeval t0, t1;
    gettimeofday(&t0, NULL);
    mach_vm_address_t found[MOST];
    int regions = 0, changed = 0;
    unsigned long long bytes = 0;
    int n = find(found, &regions, &bytes);
    // More than a game's few connections means this isn't the memory it was made for.
    if (n <= MOST)
        for (int i = 0; i < n; i++) changed += raise_timeouts(found[i]);
    if (changed) __atomic_store_n(&tries, TRIES, __ATOMIC_RELAXED);
    gettimeofday(&t1, NULL);
#ifdef BLOCK_TEST_HOST
    fprintf(stderr, "nothoyo_block: timeout fix found %d, changed %d, %d regions, %llu MB, %ld ms\n", n, changed,
            regions, bytes >> 20, (long)((t1.tv_sec - t0.tv_sec) * 1000 + (t1.tv_usec - t0.tv_usec) / 1000));
#else
    (void)t1;
#endif
}
