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

        if (hwFormat.sampleRate <= 0 || hwFormat.channelCount == 0 ||
            outFormat.sampleRate <= 0 || outFormat.channelCount == 0) {
            if (outError != NULL) {
                *outError = [NSError errorWithDomain:@"com.peelpage.dictation"
                                                code:-2
                                            userInfo:@{NSLocalizedDescriptionKey: @"Invalid audio input format"}];
            }
            return NO;
        }

        AVAudioFormat * _Nullable tapFormat = nil;
        if (fabs(outFormat.sampleRate - hwFormat.sampleRate) < 1.0 &&
            outFormat.channelCount == hwFormat.channelCount) {
            tapFormat = outFormat;
        }

        [inputNode removeTapOnBus:0];
        [inputNode installTapOnBus:0 bufferSize:bufferSize format:tapFormat block:tapBlock];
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
