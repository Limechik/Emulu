#define _POSIX_C_SOURCE 200809L
#include "EMLogStream.h"

#include <errno.h>
#include <fcntl.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <unistd.h>

struct EMLogStream {
    char *current;
    char *previous;
    int fd;
    int error;
    size_t size;
};

static int OpenSegment(const char *path)
{
    return open(path, O_WRONLY | O_CREAT | O_EXCL, 0600);
}

EMLogStream *EMLogStreamOpen(const char *current, const char *previous)
{
    EMLogStream *stream = calloc(1, sizeof *stream);
    if (!stream) return NULL;
    stream->fd = -1;
    stream->current = strdup(current);
    stream->previous = strdup(previous);
    if (stream->current && stream->previous) stream->fd = OpenSegment(stream->current);
    else errno = ENOMEM;
    if (stream->fd >= 0) return stream;

    int error = errno;
    EMLogStreamClose(stream);
    errno = error;
    return NULL;
}

static int NextSegment(EMLogStream *stream)
{
    int result = close(stream->fd);
    stream->fd = -1;
    if (result < 0 || rename(stream->current, stream->previous) < 0) return -1;
    stream->fd = OpenSegment(stream->current);
    stream->size = 0;
    return stream->fd;
}

void EMLogStreamWrite(EMLogStream *stream, const void *bytes, size_t count)
{
    if (!stream || stream->error) return;
    const unsigned char *data = bytes;
    while (count) {
        if (stream->size == EMLogSegmentLimit && NextSegment(stream) < 0) {
            stream->error = errno;
            return;
        }
        size_t available = EMLogSegmentLimit - stream->size;
        size_t chunk = count < available ? count : available;
        ssize_t written = write(stream->fd, data, chunk);
        if (written < 0 && errno == EINTR) continue;
        if (written <= 0) {
            stream->error = written < 0 ? errno : EIO;
            return;
        }
        stream->size += (size_t)written;
        data += written;
        count -= (size_t)written;
    }
}

int EMLogStreamClose(EMLogStream *stream)
{
    if (!stream) return 0;
    int error = stream->error;
    if (stream->fd >= 0 && close(stream->fd) < 0 && !error) error = errno;
    free(stream->current);
    free(stream->previous);
    free(stream);
    return error;
}
