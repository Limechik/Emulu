#define _POSIX_C_SOURCE 200809L
#include "EMLogStream.h"

#include <assert.h>
#include <errno.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/stat.h>
#include <sys/wait.h>
#include <unistd.h>

static void CheckFile(const char *path, const void *expected, size_t count)
{
    FILE *file = fopen(path, "rb");
    assert(file);
    void *bytes = malloc(count);
    assert(bytes);
    assert(fread(bytes, 1, count, file) == count);
    assert(memcmp(bytes, expected, count) == 0);
    assert(fgetc(file) == EOF);
    assert(fclose(file) == 0);
    free(bytes);
}

int main(void)
{
    char directory[] = "/tmp/emulu-log-test.XXXXXX";
    assert(mkdtemp(directory));
    char current[128], previous[128];
    snprintf(current, sizeof current, "%s/run.log", directory);
    snprintf(previous, sizeof previous, "%s/run.prev", directory);

    unsigned char *block = malloc(EMLogSegmentLimit);
    assert(block);
    const char message[] = "java.lang.IllegalStateException: Emulu crash test\n";
    pid_t pid = fork();
    assert(pid >= 0);
    if (!pid) {
        EMLogStream *stream = EMLogStreamOpen(current, previous);
        if (!stream) _exit(1);

        memset(block, 'A', EMLogSegmentLimit);
        EMLogStreamWrite(stream, block, EMLogSegmentLimit);
        memset(block, 'B', EMLogSegmentLimit);
        EMLogStreamWrite(stream, block, EMLogSegmentLimit);
        EMLogStreamWrite(stream, message, sizeof message - 1);

        // Terminate without running a normal close or flushing user-space buffers.
        _exit(0);
    }
    int status;
    assert(waitpid(pid, &status, 0) == pid && WIFEXITED(status) && WEXITSTATUS(status) == 0);
    memset(block, 'B', EMLogSegmentLimit);
    CheckFile(previous, block, EMLogSegmentLimit);
    CheckFile(current, message, sizeof message - 1);
    assert(EMLogStreamOpen(current, previous) == NULL && errno == EEXIST);

    assert(unlink(current) == 0);
    assert(unlink(previous) == 0);
    assert(mkdir(previous, 0700) == 0);
    EMLogStream *stream = EMLogStreamOpen(current, previous);
    assert(stream);
    EMLogStreamWrite(stream, block, EMLogSegmentLimit);
    EMLogStreamWrite(stream, message, sizeof message - 1);
    assert(EMLogStreamClose(stream) != 0);
    CheckFile(current, block, EMLogSegmentLimit);

    assert(unlink(current) == 0);
    assert(rmdir(previous) == 0);
    assert(rmdir(directory) == 0);
    free(block);
    puts("PASS persistent console tail after process termination and rotation failure");
    return 0;
}
