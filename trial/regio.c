// regio: 32-bit register access through a PCI resource file (root).
//   regio <resource> r <off> [count]
//   regio <resource> w <off> <val>
#include <stdio.h>
#include <stdlib.h>
#include <stdint.h>
#include <string.h>
#include <fcntl.h>
#include <unistd.h>
#include <sys/mman.h>
#include <sys/stat.h>
int main(int argc, char **argv) {
    if (argc < 4) { fprintf(stderr, "usage\n"); return 2; }
    int fd = open(argv[1], O_RDWR | O_SYNC);
    if (fd < 0) { perror("open"); return 1; }
    struct stat st; fstat(fd, &st);
    volatile uint32_t *m = mmap(NULL, st.st_size, PROT_READ | PROT_WRITE, MAP_SHARED, fd, 0);
    if (m == MAP_FAILED) { perror("mmap"); return 1; }
    unsigned long off = strtoul(argv[3], NULL, 0);
    if (off + 4 > (unsigned long)st.st_size || (off & 3)) { fprintf(stderr, "bad offset\n"); return 2; }
    if (argv[2][0] == 'r') {
        int n = argc > 4 ? atoi(argv[4]) : 1;
        for (int i = 0; i < n && off + 4 * i + 4 <= (unsigned long)st.st_size; i++)
            printf("%08lx: %08x\n", off + 4 * i, m[(off >> 2) + i]);
    } else if (argv[2][0] == 'w' && argc > 4) {
        m[off >> 2] = (uint32_t)strtoul(argv[4], NULL, 0);
    } else return 2;
    return 0;
}
