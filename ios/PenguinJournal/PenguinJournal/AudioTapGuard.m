#import "AudioTapGuard.h"
#import <math.h>

BOOL PJPrepareAndStartInputTapSafely(
    AVAudioEngine *engine,
    AVAudioFrameCount bufferSize,
    AVAudioNodeTapBlock tapBlock,
    NSError * _Nullable * _Nullable outError
) {
    @try {
        AVAudioInputNode *inputNode = engine.inputNode;
        AVAudioFormat *hwFormat = [inputNode inputFormatForBus:0];
        AVAudioFormat *outFormat = [inputNode outputFormatForBus:0];

        if (hwFormat.sampleRate <= 0 || hwFormat.channelCount == 0) {
            if (outError != NULL) {
                *outError = [NSError errorWithDomain:@"com.peelpage.dictation"
                                                code:-2
                                            userInfo:@{NSLocalizedDescriptionKey: @"Invalid audio input format"}];
            }
            return NO;
        }

        // Passing nil when Bluetooth HFP hardware sampleRate differs from bus outputFormat triggers
        // an AUGraphNodeBaseV3::CreateRecordingTap sampleRate assertion failure. Always bind an explicit
        // format whose sampleRate matches the active hardware input route.
        AVAudioFormat *tapFormat = nil;
        if (outFormat.sampleRate > 0 &&
            outFormat.channelCount > 0 &&
            fabs(outFormat.sampleRate - hwFormat.sampleRate) < 1.0 &&
            outFormat.channelCount == hwFormat.channelCount) {
            tapFormat = outFormat;
        } else {
            tapFormat = [[AVAudioFormat alloc] initStandardFormatWithSampleRate:hwFormat.sampleRate
                                                                       channels:hwFormat.channelCount] ?: hwFormat;
        }

        [inputNode removeTapOnBus:0];
        @try {
            [inputNode installTapOnBus:0 bufferSize:bufferSize format:tapFormat block:tapBlock];
        } @catch (NSException *tapException) {
            [inputNode removeTapOnBus:0];
            if (tapFormat != hwFormat) {
                [inputNode installTapOnBus:0 bufferSize:bufferSize format:hwFormat block:tapBlock];
            } else {
                @throw tapException;
            }
        }
        [engine prepare];

        NSError *startError = nil;
        BOOL started = [engine startAndReturnError:&startError];
        if (!started) {
            [inputNode removeTapOnBus:0];
            if (outError != NULL) {
                *outError = startError ?: [NSError errorWithDomain:@"com.peelpage.dictation"
                                                              code:-3
                                                          userInfo:@{NSLocalizedDescriptionKey: @"Audio engine failed to start"}];
            }
            return NO;
        }
        return YES;
    } @catch (NSException *exception) {
        @try {
            if (engine.isRunning) {
                [engine stop];
            }
            [engine reset];
        } @catch (NSException *ignored) {
            (void)ignored;
        }
        if (outError != NULL) {
            NSString *reason = exception.reason ?: exception.name ?: @"Audio engine exception";
            *outError = [NSError errorWithDomain:@"com.peelpage.dictation"
                                            code:-1
                                        userInfo:@{NSLocalizedDescriptionKey: reason}];
        }
        return NO;
    }
}

void PJStopAudioEngineSafely(AVAudioEngine *engine, BOOL removeTap) {
    @try {
        if (engine.isRunning) {
            [engine stop];
        }
        if (removeTap) {
            [engine.inputNode removeTapOnBus:0];
        }
        [engine reset];
    } @catch (NSException *ignored) {
        (void)ignored;
    }
}
