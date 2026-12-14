// Stands in for Wine's ws2_32.so and dnsapi.so: a library of its own that looks names up.
#include <arpa/inet.h>
#include <netdb.h>
#include <resolv.h>
#include <stdio.h>
#include <string.h>
#include <sys/socket.h>
#include <unistd.h>

// Prints what one way of looking a name up gives.
__attribute__((visibility("default"))) void lookup(const char *how, const char *name) {
    char text[INET6_ADDRSTRLEN];
    if (!strncmp(how, "getaddrinfo", 11)) {
        struct addrinfo hints = { .ai_flags = AI_CANONNAME, .ai_socktype = SOCK_STREAM }, *res, *a;
        hints.ai_family = !strcmp(how, "getaddrinfo4") ? AF_INET : !strcmp(how, "getaddrinfo6") ? AF_INET6 : AF_UNSPEC;
        int e = getaddrinfo(name, "443", &hints, &res);
        if (e) { printf("error %d\n", e); return; }
        printf("%s", res->ai_canonname ? res->ai_canonname : "-");
        for (a = res; a; a = a->ai_next) {
            const void *at = a->ai_family == AF_INET ? (const void *)&((struct sockaddr_in *)a->ai_addr)->sin_addr
                                                     : (const void *)&((struct sockaddr_in6 *)a->ai_addr)->sin6_addr;
            int port = ntohs(((struct sockaddr_in *)a->ai_addr)->sin_port);
            printf(" %s:%d", inet_ntop(a->ai_family, at, text, sizeof(text)), port);
        }
        printf("\n");
        freeaddrinfo(res);
    } else if (!strcmp(how, "gethostbyname")) {
        struct hostent *h = gethostbyname(name);
        if (!h) { printf("error %d\n", h_errno); return; }
        printf("%s %s\n", h->h_name, inet_ntop(h->h_addrtype, h->h_addr_list[0], text, sizeof(text)));
    } else if (!strcmp(how, "first-request")) {
        // A request that looks the name up twice, then a later one.
        lookup("getaddrinfo4", name);
        lookup("getaddrinfo4", name);
        usleep(600000);
        lookup("getaddrinfo4", name);
    } else if (!strcmp(how, "res_query")) {
        unsigned char answer[512];
        int n = res_query(name, 1, 1, answer, sizeof(answer));
        printf(n < 0 ? "error %d\n" : "answered\n", h_errno);
    }
}
