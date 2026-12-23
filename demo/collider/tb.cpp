// Native run of the kernel source. Reads cfg (192 bytes) from the file given, prints
// the records as hex: start length end
#include <ap_int.h>
#include <cstdio>
#include <cstdlib>
#include <vector>
extern "C" void collider(const ap_uint<512> *cfg, ap_uint<256> *out, unsigned long seed, unsigned long steps,
                         unsigned int maxlen, unsigned int maxrec);
int main(int argc, char **argv) {
    FILE *f = fopen(argv[1], "rb");
    unsigned long seed = strtoul(argv[2], 0, 0), steps = strtoul(argv[3], 0, 0);
    unsigned maxlen = strtoul(argv[4], 0, 0), maxrec = strtoul(argv[5], 0, 0);
    ap_uint<512> cfg[3];
    for (int k = 0; k < 3; k++) {
        unsigned char b[64];
        if (fread(b, 1, 64, f) != 64) return 1;
        for (int j = 0; j < 64; j++) cfg[k].range(8 * j + 7, 8 * j) = b[j];
    }
    std::vector<ap_uint<256> > out(maxrec + 1);
    collider(cfg, out.data(), seed, steps, maxlen, maxrec);
    unsigned n = out[0].to_uint();
    for (unsigned i = 1; i <= n; i++) {
        ap_uint<256> r = out[i];
        ap_uint<96> st = r.range(95, 0), en = r.range(223, 128);
        printf("%s %u %s\n", st.to_string(16, true).c_str(), r.range(127, 96).to_uint(),
               en.to_string(16, true).c_str());
    }
    return 0;
}
