/* Minimal static insmod: finit_module(2) wrapper.
   Usage: grubfm-insmod module.ko [params]
   Exit 0 on success (or already loaded), 1 otherwise. */
#define _GNU_SOURCE
#include <stdio.h>
#include <fcntl.h>
#include <unistd.h>
#include <errno.h>
#include <string.h>
#include <sys/syscall.h>
int main(int argc, char **argv) {
    if (argc < 2) return 1;
    int fd = open(argv[1], O_RDONLY | O_CLOEXEC);
    if (fd < 0) { perror(argv[1]); return 1; }
    const char *params = argc > 2 ? argv[2] : "";
    long r = syscall(SYS_finit_module, fd, params, 0);
    if (r != 0 && errno != EEXIST) {
        fprintf(stderr, "insmod %s: %s\n", argv[1], strerror(errno));
        return 1;
    }
    return 0;
}
