#include <zlib.h>

/// Inflate a raw DEFLATE stream, as used by the entries of a ZIP archive.
/// The caller owns the returned buffer and must release it with `czlib_free`.
int czlib_inflate_raw(
  const unsigned char *source, unsigned long sourceLength, unsigned char **output,
  unsigned long *outputLength);
void czlib_free(void *buffer);
