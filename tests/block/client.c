// client <block dylib|-> <first|last> <how> <name>: loads the block library the way FEX's Wine
// does, before or after the library that looks names up, then looks one up.
#include <dlfcn.h>
#include <stdio.h>
#include <string.h>

int main(int argc, char **argv) {
    if (argc != 6) { fprintf(stderr, "usage: client <block|-> <lookup lib> <first|last> <how> <name>\n"); return 2; }
    int first = !strcmp(argv[3], "first");
    void *block = NULL, *lib;
    if (first && strcmp(argv[1], "-") && !(block = dlopen(argv[1], RTLD_NOW))) { puts(dlerror()); return 1; }
    if (!(lib = dlopen(argv[2], RTLD_NOW))) { puts(dlerror()); return 1; }
    if (!first && strcmp(argv[1], "-") && !(block = dlopen(argv[1], RTLD_NOW))) { puts(dlerror()); return 1; }
    void (*lookup)(const char *, const char *) = (void (*)(const char *, const char *))dlsym(lib, "lookup");
    lookup(argv[4], argv[5]);
    return 0;
}
