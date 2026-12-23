#import <Foundation/Foundation.h>
#import <CoreAudio/CoreAudio.h>

// One private, device-scoped path for fixed-level devices without DDC.
@interface Gain : NSObject
- (BOOL)start:(AudioDeviceID)device percent:(int)percent;
- (void)setPercent:(int)percent;
- (void)stop;
@property(readonly) OSStatus error;
@end

void applyGain(const AudioBufferList *input, UInt32 offset, AudioBufferList *output,
               float previous, float next);
