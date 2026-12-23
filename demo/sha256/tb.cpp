// Native check of the kernel source: hashes the 32-byte messages on stdin, writes digests to stdout.
#include <ap_int.h>
#include <cstdio>
#include <vector>
extern "C" void sha256_batch(const ap_uint<256> *in, ap_uint<256> *out, unsigned int n);
int main() {
    std::vector<ap_uint<256> > in, out;
    unsigned char b[32];
    while (fread(b, 1, 32, stdin) == 32) {
        ap_uint<256> v = 0;
        for (int j = 0; j < 32; j++) v.range(8 * j + 7, 8 * j) = b[j];
        in.push_back(v);
    }
    out.resize(in.size());
    sha256_batch(in.data(), out.data(), in.size());
    for (size_t i = 0; i < out.size(); i++) {
        for (int j = 0; j < 32; j++) b[j] = (unsigned char)out[i].range(8 * j + 7, 8 * j).to_uint();
        fwrite(b, 1, 32, stdout);
    }
    return 0;
}
