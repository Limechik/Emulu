#ifndef EM_LOG_STREAM_H
#define EM_LOG_STREAM_H

#include <stddef.h>

enum { EMLogSegmentLimit = 128 * 1024 };

typedef struct EMLogStream EMLogStream;

// Owns the newest segment and keeps the previous one when the current segment fills.
EMLogStream *EMLogStreamOpen(const char *current, const char *previous);
void EMLogStreamWrite(EMLogStream *stream, const void *bytes, size_t count);
int EMLogStreamClose(EMLogStream *stream);

#endif
