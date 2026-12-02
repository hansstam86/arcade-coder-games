#include "czlib.h"
#include <string.h>
#include <zlib.h>

int ac_deflate_huffman(const uint8_t *in, size_t inlen, uint8_t *out, size_t outcap, size_t *outlen) {
    z_stream s;
    memset(&s, 0, sizeof s);
    if (deflateInit2(&s, 9, Z_DEFLATED, -15, 8, Z_HUFFMAN_ONLY) != Z_OK) return -1;
    s.next_in = (Bytef *)in;
    s.avail_in = (uInt)inlen;
    s.next_out = out;
    s.avail_out = (uInt)outcap;
    int rc = deflate(&s, Z_FINISH);
    *outlen = outcap - s.avail_out;
    deflateEnd(&s);
    return rc == Z_STREAM_END ? 0 : -2;
}

int ac_inflate_raw(const uint8_t *in, size_t inlen, uint8_t *out, size_t outcap, size_t *outlen) {
    z_stream s;
    memset(&s, 0, sizeof s);
    if (inflateInit2(&s, -15) != Z_OK) return -1;
    s.next_in = (Bytef *)in;
    s.avail_in = (uInt)inlen;
    s.next_out = out;
    s.avail_out = (uInt)outcap;
    int rc = inflate(&s, Z_SYNC_FLUSH);
    *outlen = outcap - s.avail_out;
    inflateEnd(&s);
    return (rc == Z_OK || rc == Z_STREAM_END || rc == Z_BUF_ERROR) ? 0 : rc;
}
