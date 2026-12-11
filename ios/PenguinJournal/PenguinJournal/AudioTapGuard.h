#import <AVFoundation/AVFoundation.h>
#import <Foundation/Foundation.h>

NS_ASSUME_NONNULL_BEGIN

/// Safely inspects hardware/bus audio formats, installs the recording tap on bus 0,
/// prepares and starts `engine`, catching any Objective-C `NSException` raised by
/// `AVAudioEngine` / `AUGraphNodeBaseV3::CreateRecordingTap` and surfacing it as an `NSError`.
BOOL PJPrepareAndStartInputTapSafely(
    AVAudioEngine *engine,
    AVAudioFrameCount bufferSize,
    AVAudioNodeTapBlock tapBlock,
    NSError * _Nullable * _Nullable outError
);

/// Safely stops `engine`, removes any bus 0 tap, and resets the engine without risking
/// an Objective-C `NSException` during audio route tear-down.
void PJStopAudioEngineSafely(AVAudioEngine *engine, BOOL removeTap);

NS_ASSUME_NONNULL_END
