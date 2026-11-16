/* Small freestanding runtime for compiler-generated structure copies/initializers.
 * The portable Caitsidhe driver itself does not require libc.
 */
#include <stddef.h>

void *memcpy(void *restrict destination, const void *restrict source, size_t length)
{
    unsigned char *d = destination;
    const unsigned char *s = source;
    size_t i;
    for (i = 0; i < length; ++i) d[i] = s[i];
    return destination;
}

void *memset(void *destination, int value, size_t length)
{
    unsigned char *d = destination;
    size_t i;
    for (i = 0; i < length; ++i) d[i] = (unsigned char)value;
    return destination;
}
