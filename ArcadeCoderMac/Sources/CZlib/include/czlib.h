#ifndef CZLIB_H
#define CZLIB_H
#include <stddef.h>
#include <stdint.h>

/// Raw DEFLATE, level 9, Huffman-only (no LZ77 back-references).
/// The board's stock inflater corrupts back-references.
int ac_deflate_huffman(const uint8_t *in, size_t inlen, uint8_t *out, size_t outcap, size_t *outlen);

/// Raw inflate. Returns 0 on success (partial output is allowed), nonzero on a corrupt stream.
int ac_inflate_raw(const uint8_t *in, size_t inlen, uint8_t *out, size_t outcap, size_t *outlen);
#endif
