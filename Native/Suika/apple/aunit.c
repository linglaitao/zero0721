/* -*- indent-tabs-mode: nil; tab-width: 4; c-basic-offset: 4; -*- */

/*
 * Suika2
 * Copyright (C) 2001-2016, Keiichi Tabata. All rights reserved.
 */

/*
 * Audio Unit ミキサ
 *
 * [Changes]
 *  - 2016/06/17 作成
 *  - 2016/07/03 ミキシング実装
 */

#include <AudioUnit/AudioUnit.h>
#include <pthread.h>

#include "../suika.h"
#include <stdatomic.h>
#include <AudioToolbox/AudioToolbox.h>
#include "aunit.h"

/* フォーマット */
#define SAMPLING_RATE   (44100)
#define CHANNELS        (2)
#define DEPTH           (16)
#define FRAME_SIZE      (4)

/* 一時保管するサンプル数 */
#define TMP_SAMPLES     (512)

/* オーディオユニット */
static AudioUnit au;

/* コールバックスレッドとの同期用 */
static pthread_mutex_t mutex = PTHREAD_MUTEX_INITIALIZER;

/* 入力ストリーム */
static struct wave *wave[MIXER_STREAMS];

/* ボリューム */
static _Atomic(float) volume[MIXER_STREAMS];

/* 再生終了フラグ */
static _Atomic(bool) finish[MIXER_STREAMS];

/* サンプルの一時保管場所 */
static uint32_t tmpBuf[TMP_SAMPLES];

/* 初期化済みか */
static bool isInitialized;

/* 再生を開始済みか */
static bool isPlaying;
static atomic_uint activeFrames;
static atomic_uint callbacks;
static bool offline;
#ifdef S2_TRACE
static uint32_t recording[44100*18];
static int captured;
#endif
unsigned S2AudioFrames(void) { return atomic_load(&activeFrames); }
bool S2OfflineAudio(void) { return offline; }

/* 前方参照 */
static bool create_audio_unit(void);
static void destroy_audio_unit(void);
static OSStatus callback(void *inRef,
                         AudioUnitRenderActionFlags *ioActionFlags,
                         const AudioTimeStamp *inTimeStamp,
                         UInt32 inBusNumber,
                         UInt32 inNumberFrames,
                         AudioBufferList *ioData);
static void mul_add_pcm(uint32_t *dst, uint32_t *src, float vol, int samples);

/*
 * ミキサの初期化処理を行う
 */
bool init_aunit(void)
{
    int n;
    bool ret;

    memset(wave, 0, sizeof(wave));
    atomic_store(&activeFrames, 0);
    atomic_store(&callbacks, 0);
#ifdef S2_TRACE
    captured = 0;
#endif
    offline = false;
    isPlaying = false;
    for (n = 0; n < MIXER_STREAMS; n++) {
        volume[n] = 1.0f;
        finish[n] = true;
    }
    ret = create_audio_unit();
    isInitialized = ret;
    if (ret) {
        isPlaying = AudioOutputUnitStart(au) == noErr;
        if (isPlaying) return true;
    }
    if (au) destroy_audio_unit();
    isInitialized = false;
#if TARGET_OS_SIMULATOR
    offline = true;
    return true;
#else
    return false;
#endif
}

/* オーディオユニットを作成する */
    if(!create_audio_unit())
        return false;

    /* ミューテックスを初期化する */
    pthread_mutex_init(&mutex, NULL);

    /* ボリュームを設定する */
    for (n = 0; n < MIXER_STREAMS; n++)
        volume[n] = 1.0f;

    /* 初期化済みとする */
    isInitialized = true;

    /* オーディオ再生を開始する */
    ret = AudioOutputUnitStart(au) == noErr;
    if (!ret)
        log_api_error("AudioOutputUnitStart");
    else
        isPlaying = true;

    return ret;
}

/* オーディオユニットを作成する */
static bool create_audio_unit(void)
{
    AudioComponentDescription cd;
    AudioComponent comp;
    AURenderCallbackStruct cb;
    AudioStreamBasicDescription streamFormat;

    /* オーディオコンポーネントを取得する */
    cd.componentType = kAudioUnitType_Output;
#ifdef SUIKA_TARGET_IOS
    cd.componentSubType = kAudioUnitSubType_RemoteIO;
#else
    cd.componentSubType = kAudioUnitSubType_DefaultOutput;
#endif
    cd.componentManufacturer = kAudioUnitManufacturer_Apple;
    cd.componentFlags = 0;
    cd.componentFlagsMask = 0;
    comp = AudioComponentFindNext(NULL, &cd);
    if(comp == NULL) {
        log_api_error("AudioComponentFindNext");
        return false;
    }
    if(AudioComponentInstanceNew(comp, &au) != noErr) {
        log_api_error("AudioComponentInstanceNew");
        return false;
    }

    /* コールバックをセットする */
    cb.inputProc = callback;
    cb.inputProcRefCon = NULL;
    if(AudioUnitSetProperty(au, kAudioUnitProperty_SetRenderCallback,
                            kAudioUnitScope_Input, 0, &cb,
                            sizeof(AURenderCallbackStruct)) != noErr) {
        log_api_error("AudioUnitSetProperty");
        return false;
    }

    /* フォーマットを設定する */
    streamFormat.mSampleRate = 44100.0;
    streamFormat.mFormatID = kAudioFormatLinearPCM;
    streamFormat.mFormatFlags = kAudioFormatFlagIsSignedInteger |
                                kAudioFormatFlagIsPacked;
    streamFormat.mBitsPerChannel = 16;
    streamFormat.mChannelsPerFrame = 2;
    streamFormat.mFramesPerPacket = 1;
    streamFormat.mBytesPerFrame = 4;
    streamFormat.mBytesPerPacket = 4;
    streamFormat.mReserved = 0;
    if(AudioUnitSetProperty(au, kAudioUnitProperty_StreamFormat,
                            kAudioUnitScope_Input, 0, &streamFormat,
                            sizeof(streamFormat)) != noErr) {
        log_api_error("AudioUnitSetProperty");
        return false;
    }

    if(AudioUnitInitialize(au) != noErr) {
        log_api_error("AudioUnitInitialize");
        return false;
    }
    return true;
}

/*
 * ミキサの終了処理を行う
 */
void cleanup_aunit(void)
{
    if (isInitialized) destroy_audio_unit();
    isInitialized = isPlaying = offline = false;
    memset(wave, 0, sizeof(wave));
}

/* オーディオユニットを破棄する */
static void destroy_audio_unit(void)
{
    AudioOutputUnitStop(au);
    AudioUnitUninitialize(au);
    AudioComponentInstanceDispose(au);
    au = NULL;
}

/*
 * サウンドを再生を開始する
 */
bool play_sound(int stream, struct wave *w)
{
    bool ret;

    ret = true;
    pthread_mutex_lock(&mutex);
    {
        /* 再生中のストリームをセットする */
        wave[stream] = w;

        /* 再生終了フラグをクリアする */
        finish[stream] = false;

    }
    pthread_mutex_unlock(&mutex);

    return ret;
}

/*
 * サウンドの再生を停止する
 */
bool stop_sound(int stream)
{
    bool ret;

    ret = true;
    pthread_mutex_lock(&mutex);
    {
        /* 再生中のストリームをなしとする */
        wave[stream] = NULL;

        /* 再生終了フラグをセットする */
        finish[stream] = true;
    }
    pthread_mutex_unlock(&mutex);

    return ret;
}

/*
 * サウンドのボリュームを設定する
 */
bool set_sound_volume(int stream, float vol)
{
    /*
     * pthread_mutex_lock(&mutex);
     * {
     */

    volume[stream] = vol;

    /*
     * }
     * pthread_mutex_unlock(&mutex);
     */

    return true;
}

/*
 * サウンドが再生終了したか調べる
 */
bool is_sound_finished(int stream)
{
    if (finish[stream])
        return true;

    return false;
}

/*
 * コールバックスレッド
 */

/* コールバック */
static OSStatus callback(void *inRef,
                         AudioUnitRenderActionFlags *ioActionFlags,
                         const AudioTimeStamp *inTimeStamp,
                         UInt32 inBusNumber,
                         UInt32 inNumberFrames,
                         AudioBufferList *ioData)
{
    uint32_t *samplePtr;
    int stream, ret, remain, readSamples;

    UNUSED_PARAMETER(inRef);
    UNUSED_PARAMETER(ioActionFlags);
    UNUSED_PARAMETER(inTimeStamp);
    UNUSED_PARAMETER(inBusNumber);

    /* 再生バッファをひとまずゼロクリアする */
    if (!ioData || !ioData->mNumberBuffers || !ioData->mBuffers[0].mData ||
        ioData->mBuffers[0].mDataByteSize < inNumberFrames * sizeof(uint32_t)) return kAudio_ParamError;
    atomic_fetch_add(&callbacks, 1);
    samplePtr = (uint32_t *)ioData->mBuffers[0].mData;
    memset(samplePtr, 0, sizeof(uint32_t) * inNumberFrames);

    pthread_mutex_lock(&mutex);
    {
        remain = (int)inNumberFrames;
        while (remain > 0) {
            /* 1回に読み込むサンプル数を求める */
            readSamples = remain > TMP_SAMPLES ? TMP_SAMPLES : remain;

            /* 各ストリームについて */
            for (stream = 0; stream < MIXER_STREAMS; stream++) {
                /* 再生中でなければサンプルを取得しない */
                if (wave[stream] == NULL)
                    continue;

                /* 入力ストリームからサンプルを取得する */
                ret = get_wave_samples(wave[stream], tmpBuf, readSamples);

                /* ストリームの終端に達した場合 */
                if(ret < readSamples) {
                    /* 足りない分を0クリアする */
                    memset(tmpBuf + ret, 0,
                           (size_t)(readSamples - ret) * sizeof(uint32_t));

                    /* 再生中のストリームをなしとする */
                    wave[stream] = NULL;

                    /* 再生終了フラグをセットする */
                    finish[stream] = true;
                }

                /* ミキシングを行う */
                mul_add_pcm(samplePtr, tmpBuf, volume[stream], readSamples);
            }

            /* 書き込み位置を進める */
            samplePtr += readSamples;
            remain -= readSamples;
        }
    }
    pthread_mutex_unlock(&mutex);

    samplePtr = (uint32_t *)ioData->mBuffers[0].mData;
    unsigned nonzero = 0;
    for (unsigned i=0;i<inNumberFrames;i++) if (samplePtr[i]) nonzero++;
    atomic_fetch_add(&activeFrames,nonzero);
#ifdef S2_TRACE
    if (nonzero || captured) {
        int space = 44100*18 - captured;
        int n = inNumberFrames < (unsigned)space ? (int)inNumberFrames : space;
        memcpy(recording+captured,samplePtr,n*sizeof(uint32_t));
        captured+=n;
    }
#endif
    return noErr;
}

/*
 * サウンドを一時停止する
 */
void pause_sound(void)
{
    // Stopping while holding the mix lock can deadlock the RemoteIO callback.
    if (isPlaying) AudioOutputUnitStop(au);
    isPlaying=false;
}

void resume_sound(void)
{
    if (isInitialized && !isPlaying && !offline)
        isPlaying = AudioOutputUnitStart(au) == noErr;
}

void S2PumpSimulatorAudio(unsigned frames, bool allowFallback)
{
#if TARGET_OS_SIMULATOR
    // Headless hosts may expose no output device. Pull the same mixer callback offline.
    if (!offline && allowFallback && !atomic_load(&callbacks)) {
        pause_sound();
        offline = true;
    }
    if (!offline) return;
    uint32_t data[2048];
    while (frames > 0) {
        unsigned n = frames > 2048 ? 2048 : frames;
        AudioBufferList buffers = { .mNumberBuffers=1, .mBuffers={{2, n * 4, data}} };
        callback(NULL,NULL,NULL,0,n,&buffers);
        frames -= n;
    }
#endif
}

void S2WriteAudioTrace(const char *path)
{
#ifdef S2_TRACE
    FILE *f = fopen(path,"wb");
    if (!f) return;
    uint32_t bytes = (uint32_t)captured*4;
    uint32_t header[] = { 0x46464952, bytes+36, 0x45564157, 0x20746d66, 16,
                          0x00020001,44100,176400,0x00100004,0x61746164,bytes };
    fwrite(header,1,sizeof(header),f);
    fwrite(recording,1,bytes,f);
    fclose(f);
#endif
}

static void mul_add_pcm(uint32_t *dst, uint32_t *src, float vol, int samples)
{
    float scale;
    int i;
    int32_t il, ir; /* intermediate L/R */
    int16_t sl, sr; /* source L/R*/
    int16_t dl, dr; /* destination L/R */

    /* スケールファクタを指数関数にする */
    scale = (powf(10.0f, vol) - 1.0f) / (10.0f - 1.0f);

    /* 各サンプルを合成する */
    for (i = 0; i < samples; i++) {
        dl = (int16_t)(uint16_t)dst[i];
        dr = (int16_t)(uint16_t)(dst[i] >> 16);

        sl = (int16_t)(uint16_t)src[i];
        sr = (int16_t)(uint16_t)(src[i] >> 16);

        il = (int32_t)dl + (int32_t)(sl * scale);
        ir = (int32_t)dr + (int32_t)(sr * scale);

        il = il > 32767 ? 32767 : il;
        il = il < -32768 ? -32768 : il;
        ir = ir > 32767 ? 32767 : ir;
        ir = ir < -32768 ? -32768 : ir;

        dst[i] = ((uint32_t)(uint16_t)(int16_t)il) |
                 (((uint32_t)(uint16_t)(int16_t)ir) << 16);
    }
}
