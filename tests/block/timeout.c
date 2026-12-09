// timeout <block|-> <few|many|late|later> <name>: loads the block library over curl connections in
// plain memory and prints their timeouts after a lookup. late and later look up before they exist.
#include <dlfcn.h>
#include <netdb.h>
#include <stdint.h>
#include <stdio.h>
#include <string.h>
#include <sys/mman.h>

static void put(uint8_t *at, uint32_t magic, uint32_t timeout, uint32_t connect) {
    memcpy(at, &magic, 4);
    memcpy(at + 0x2f8, &timeout, 4);
    memcpy(at + 0x2fc, &connect, 4);
}

int main(int argc, char **argv) {
    if (argc != 4) { fprintf(stderr, "usage: timeout <block|-> <few|many|late|later> <name>\n"); return 2; }
    uint8_t *mem = mmap(NULL, 0x10000, PROT_READ | PROT_WRITE, MAP_ANON | MAP_PRIVATE, -1, 0);
    if (mem == MAP_FAILED) return 1;
    memset(mem, 0, 0x10000);
    if (strcmp(argv[1], "-") && !dlopen(argv[1], RTLD_NOW)) { puts(dlerror()); return 1; }
    struct addrinfo hints = { .ai_family = AF_INET, .ai_socktype = SOCK_STREAM }, *res = NULL;
    int early = !strcmp(argv[2], "late") ? 5 : !strcmp(argv[2], "later") ? 6 : 0;
    for (int i = 0; i < early; i++)
        if (!getaddrinfo(argv[3], "443", &hints, &res)) freeaddrinfo(res);
    // Two of the game's connections, then one with its own timeout, one without the marker and
    // one off the heap's alignment.
    static const size_t at[] = { 0x100, 0x1100, 0x2100, 0x3100, 0x4108, 0x5100, 0x6100, 0x7100 };
    put(mem + at[0], 0xC0DEDBADu, 1000, 1000);
    put(mem + at[1], 0xC0DEDBADu, 1000, 0);
    put(mem + at[2], 0xC0DEDBADu, 5000, 1000);
    put(mem + at[3], 0, 1000, 1000);
    put(mem + at[4], 0xC0DEDBADu, 1000, 1000);
    int shown = 5;
    if (!strcmp(argv[2], "many")) {
        for (int i = 5; i < 8; i++) put(mem + at[i], 0xC0DEDBADu, 1000, 1000);
        shown = 8;
    }
    if (!getaddrinfo(argv[3], "443", &hints, &res)) freeaddrinfo(res);
    for (int i = 0; i < shown; i++) {
        uint32_t t, c;
        memcpy(&t, mem + at[i] + 0x2f8, 4);
        memcpy(&c, mem + at[i] + 0x2fc, 4);
        printf("%s%u %u", i ? " | " : "", t, c);
    }
    putchar('\n');
    return 0;
}
