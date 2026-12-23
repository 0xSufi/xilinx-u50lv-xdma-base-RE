// icapjump: through an AXI HWICAP in a PCI BAR, set the warm-boot address and
// issue IPROG. Mirrors the header of the factory image on the card's flash:
//   BSPI=0x66C (4-byte quad read), CMD 0x12, TIMER=0x4000A000, WBSTAR=<addr>, IPROG.
//   icapjump <resource> <icap_off> <wbstar> probe   -> read status only
//   icapjump <resource> <icap_off> <wbstar> fifo    -> fill FIFO, check vacancy, clear FIFO (nothing sent)
//   icapjump <resource> <icap_off> <wbstar> GO      -> send
#include <stdio.h>
#include <stdlib.h>
#include <stdint.h>
#include <string.h>
#include <fcntl.h>
#include <unistd.h>
#include <sys/mman.h>
#include <sys/stat.h>
#define WF  0x100
#define CR  0x10C
#define SR  0x110
#define WFV 0x114
#define RFO 0x118
#define ASR 0x11C
static volatile uint32_t *m; static unsigned long base;
static uint32_t rd(unsigned o) { return m[(base + o) >> 2]; }
static void wr(unsigned o, uint32_t v) { m[(base + o) >> 2] = v; }
int main(int argc, char **argv) {
    if (argc != 5) { fprintf(stderr, "usage\n"); return 2; }
    int fd = open(argv[1], O_RDWR | O_SYNC);
    if (fd < 0) { perror("open"); return 1; }
    struct stat st; fstat(fd, &st);
    base = strtoul(argv[2], NULL, 0);
    uint32_t wbstar = (uint32_t)strtoul(argv[3], NULL, 0);
    if (base + 0x200 > (unsigned long)st.st_size) { fprintf(stderr, "bad base\n"); return 2; }
    m = mmap(NULL, st.st_size, PROT_READ | PROT_WRITE, MAP_SHARED, fd, 0);
    if (m == MAP_FAILED) { perror("mmap"); return 1; }
    uint32_t sr = rd(SR), wfv = rd(WFV), cr = rd(CR), asr = rd(ASR);
    printf("SR=%08x WFV=%08x CR=%08x ASR=%08x\n", sr, wfv, cr, asr);
    if (sr == 0xffffffff || wfv == 0xffffffff || wfv == 0 || wfv > 0x10000) { printf("NOT_AN_IDLE_HWICAP\n"); return 3; }
    if (!strcmp(argv[4], "probe")) { printf("PROBE_OK\n"); return 0; }
    const uint32_t seq[] = {
        0xFFFFFFFF, 0xFFFFFFFF, 0xAA995566, 0x20000000,
        0x3003E001, 0x0000066C,           /* BSPI: 4-byte quad output read */
        0x30008001, 0x00000012,           /* CMD: BSPI_READ */
        0x20000000, 0x20000000,
        0x30022001, 0x4000A000,           /* TIMER: config watchdog, as factory image */
        0x30020001, wbstar,               /* WBSTAR */
        0x30008001, 0x0000000F,           /* CMD: IPROG */
        0x20000000, 0x20000000 };
    const int n = sizeof(seq) / sizeof(seq[0]);
    wr(CR, 0x8); wr(CR, 0x0); wr(CR, 0x4); wr(CR, 0x0);   /* sw reset, fifo clear (as the driver does) */
    usleep(1000);
    uint32_t v0 = rd(WFV);
    if (v0 < (uint32_t)n) { printf("FIFO_TOO_SMALL %u\n", v0); return 3; }
    for (int i = 0; i < n; i++) wr(WF, seq[i]);
    uint32_t v1 = rd(WFV);
    printf("WFV before=%u after=%u words=%d\n", v0, v1, n);
    if (v0 - v1 != (uint32_t)n) { wr(CR, 0x4); wr(CR, 0x0); printf("FIFO_COUNT_MISMATCH (cleared)\n"); return 3; }
    if (strcmp(argv[4], "GO")) { wr(CR, 0x4); wr(CR, 0x0); usleep(1000); printf("FIFO_OK cleared, WFV=%u\n", rd(WFV)); return 0; }
    printf("SENDING wbstar=%08x\n", wbstar); fflush(stdout);
    wr(CR, 0x1);
    printf("SENT\n"); fflush(stdout);
    return 0;
}
