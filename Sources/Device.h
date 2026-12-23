#import <Foundation/Foundation.h>
#import <CoreAudio/CoreAudio.h>

AudioDeviceID currentOutput(void);
NSString *stringProperty(AudioObjectID object, AudioObjectPropertySelector selector);
UInt32 numberProperty(AudioObjectID object, AudioObjectPropertySelector selector);
UInt32 streamCount(AudioDeviceID device, AudioObjectPropertyScope scope);
BOOL nativeVolume(AudioDeviceID device);
BOOL displayAudio(AudioDeviceID device);
@interface Monitor : NSObject
@property (readonly) int level, maximum;
+ (instancetype)monitorFor:(AudioDeviceID)device;
- (BOOL)refresh;
- (BOOL)setAndCheck:(int)value;
@end
