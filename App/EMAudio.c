#include "EMAudio.h"
#include "pal/pal.h"
#include <AudioToolbox/AudioToolbox.h>
#include <pthread.h>
#include <string.h>

enum { MixRate = 32768, FramesPerBuffer = 512, TickFrames = 128 };
enum { Off, Wave, Noise, PCM };

typedef struct {
    int kind;
    const int8_t *wave;
    const int16_t *pcm;
    uint32_t length;
    uint64_t position;
    uint64_t step;
    int volume;
    int pan;
    uint16_t lfsr;
    int noise;
} Channel;

static Channel channels[SYNTH_CHANNELS];
static AudioQueueRef audioQueue;
static pthread_mutex_t audioLock = PTHREAD_MUTEX_INITIALIZER;
static bool running, suspended;
static unsigned framesUntilTick, tickRemainder;

static uint64_t Step(uint32_t rate)
{
    return ((uint64_t)rate << 32) / MixRate;
}

static void PlayWave(int ch, const int8_t *data, int length, uint32_t rate, int volume, int pan)
{
    channels[ch] = (Channel){Wave, data, NULL, (uint32_t)length, 0, Step(rate), volume, pan, 0, 0};
}

static void PlayNoise(int ch, uint32_t rate, int volume, int pan)
{
    channels[ch] = (Channel){Noise, NULL, NULL, 0, 0, Step(rate), volume, pan, 0x7fff, 0};
}

static void PlayPCM(int ch, const int16_t *data, uint32_t samples, uint32_t rate, int volume, int pan)
{
    channels[ch] = (Channel){PCM, NULL, data, samples, 0, Step(rate), volume, pan, 0, 0};
}

static void SetVolume(int ch, int volume, int pan)
{
    channels[ch].volume = volume;
    channels[ch].pan = pan;
}

static void SetRate(int ch, uint32_t rate)
{
    channels[ch].step = Step(rate);
}

static void StopChannel(int ch)
{
    channels[ch].kind = Off;
}

static bool ChannelIsActive(int ch)
{
    return channels[ch].kind != Off;
}

static const SynthHw hardware = {PlayWave, PlayNoise, PlayPCM, SetVolume, SetRate,
                                 StopChannel, ChannelIsActive};

static int Sample(Channel *channel)
{
    uint32_t index = (uint32_t)(channel->position >> 32);
    int sample = 0;
    switch (channel->kind) {
        case Wave:
            sample = channel->wave[index % channel->length] * 256;
            break;
        case PCM:
            if (index >= channel->length) {
                channel->kind = Off;
                return 0;
            }
            sample = channel->pcm[index];
            break;
        case Noise: {
            uint32_t next = (uint32_t)((channel->position + channel->step) >> 32);
            for (uint32_t i = index; i != next; i++) {
                int bit = channel->lfsr & 1;
                channel->lfsr = (channel->lfsr >> 1) ^ (bit ? 0x6000 : 0);
                channel->noise = bit ? -32767 : 32767;
            }
            sample = channel->noise;
            break;
        }
    }
    channel->position += channel->step;
    return sample;
}

static int16_t Clip(int sample)
{
    if (sample < -32768) return -32768;
    if (sample > 32767) return 32767;
    return (int16_t)sample;
}

static void FillBuffer(void *context, AudioQueueRef queue, AudioQueueBufferRef buffer)
{
    int16_t *output = buffer->mAudioData;
    const UInt32 byteCount = FramesPerBuffer * 2 * sizeof *output;
    pthread_mutex_lock(&audioLock);
    if (!running) {
        pthread_mutex_unlock(&audioLock);
        return;
    }
    if (suspended) {
        memset(output, 0, byteCount);
    } else {
        for (unsigned frame = 0; frame < FramesPerBuffer; frame++) {
            if (!framesUntilTick) {
                tickRemainder += TickFrames * 1000;
                synth_tick(tickRemainder / MixRate);
                tickRemainder %= MixRate;
                framesUntilTick = TickFrames;
            }
            framesUntilTick--;
            int left = 0, right = 0;
            for (int i = 0; i < SYNTH_CHANNELS; i++) {
                Channel *channel = &channels[i];
                if (!channel->kind) continue;
                int sample = Sample(channel) * channel->volume / 127;
                left += sample * (127 - channel->pan) / 127;
                right += sample * channel->pan / 127;
            }
            *output++ = Clip(left / 4);
            *output++ = Clip(right / 4);
        }
    }
    buffer->mAudioDataByteSize = byteCount;
    AudioQueueEnqueueBuffer(queue, buffer, 0, NULL);
    pthread_mutex_unlock(&audioLock);
}

void EMStartAudio(void)
{
    AudioStreamBasicDescription format = {0};
    format.mSampleRate = MixRate;
    format.mFormatID = kAudioFormatLinearPCM;
    format.mFormatFlags = kLinearPCMFormatFlagIsSignedInteger | kLinearPCMFormatFlagIsPacked;
    format.mBytesPerPacket = format.mBytesPerFrame = 2 * sizeof(int16_t);
    format.mFramesPerPacket = 1;
    format.mChannelsPerFrame = 2;
    format.mBitsPerChannel = 16;
    if (AudioQueueNewOutput(&format, FillBuffer, NULL, NULL, NULL, 0, &audioQueue)) {
        audioQueue = NULL;
        return;
    }

    memset(channels, 0, sizeof channels);
    synth_init(&hardware);
    tickRemainder = framesUntilTick = 0;
    pthread_mutex_lock(&audioLock);
    running = true;
    pthread_mutex_unlock(&audioLock);
    for (unsigned i = 0; i < 3; i++) {
        AudioQueueBufferRef buffer;
        if (AudioQueueAllocateBuffer(audioQueue, FramesPerBuffer * format.mBytesPerFrame, &buffer)) {
            EMStopAudio();
            return;
        }
        FillBuffer(NULL, audioQueue, buffer);
    }
    if (AudioQueueStart(audioQueue, NULL)) EMStopAudio();
}

void EMStopAudio(void)
{
    pthread_mutex_lock(&audioLock);
    running = false;
    suspended = false;
    pthread_mutex_unlock(&audioLock);
    if (audioQueue) {
        AudioQueueDispose(audioQueue, true);
        audioQueue = NULL;
    }
}

void EMSuspendAudio(bool pause)
{
    pthread_mutex_lock(&audioLock);
    suspended = pause;
    pthread_mutex_unlock(&audioLock);
}

bool pal_audio_available(void)
{
    return audioQueue != NULL;
}

void pal_audio_song(int slot, const NjaEvent *events, uint32_t count, uint32_t start, int volume)
{
    pthread_mutex_lock(&audioLock);
    if (running) synth_song(slot, events, count, start, volume);
    pthread_mutex_unlock(&audioLock);
}

void pal_audio_pcm(int slot, const int16_t *pcm, uint32_t count, uint32_t rate,
                   uint32_t start, int volume)
{
    pthread_mutex_lock(&audioLock);
    if (running) synth_pcm(slot, pcm, count, rate, start, volume);
    pthread_mutex_unlock(&audioLock);
}

void pal_audio_stop(int slot)
{
    pthread_mutex_lock(&audioLock);
    if (running) synth_stop(slot);
    pthread_mutex_unlock(&audioLock);
}

void pal_audio_volume(int slot, int volume)
{
    pthread_mutex_lock(&audioLock);
    if (running) synth_volume(slot, volume);
    pthread_mutex_unlock(&audioLock);
}
