#include <stdlib.h>
#include <string.h>

#include <zlib.h>

// zlib ships with the iOS and macOS SDKs, so reading deflated Yomitan
// archives needs no third-party dependency.
int czlib_inflate_raw(
  const unsigned char *source, unsigned long sourceLength, unsigned char **output,
  unsigned long *outputLength)
{
  if (sourceLength == 0) {
    unsigned char *empty = malloc(1);
    if (empty == NULL) { return -1; }
    *output = empty;
    *outputLength = 0;
    return 0;
  }

  z_stream stream;
  memset(&stream, 0, sizeof(stream));
  if (inflateInit2(&stream, -MAX_WBITS) != Z_OK) { return -2; }

  unsigned long capacity = sourceLength * 4 + 4096;
  unsigned char *buffer = malloc(capacity);
  if (buffer == NULL) {
    inflateEnd(&stream);
    return -3;
  }

  stream.next_in = (unsigned char *)source;
  stream.avail_in = (uInt)sourceLength;
  stream.next_out = buffer;
  stream.avail_out = (uInt)capacity;

  for (;;) {
    if (stream.avail_out == 0) {
      unsigned long used = capacity;
      capacity *= 2;
      unsigned char *grown = realloc(buffer, capacity);
      if (grown == NULL) {
        free(buffer);
        inflateEnd(&stream);
        return -4;
      }
      buffer = grown;
      stream.next_out = buffer + used;
      stream.avail_out = (uInt)(capacity - used);
    }
    int status = inflate(&stream, Z_NO_FLUSH);
    if (status == Z_STREAM_END) { break; }
    if (status == Z_BUF_ERROR && stream.avail_in == 0) {
      // Truncated stream.
      free(buffer);
      inflateEnd(&stream);
      return -5;
    }
    if (status != Z_OK) {
      free(buffer);
      inflateEnd(&stream);
      return -6;
    }
  }

  *outputLength = capacity - stream.avail_out;
  *output = buffer;
  inflateEnd(&stream);
  return 0;
}

void czlib_free(void *buffer) { free(buffer); }
