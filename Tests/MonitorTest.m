#import "Device.h"
// Explicitly run with --one-step to test an attached monitor. Never raise it
// above the initial reading. Stop if the route or the observed level changed.
int main(int argc, char **argv) { @autoreleasepool {
    AudioDeviceID d=currentOutput();
    Monitor *m=[Monitor monitorFor:d];
    printf("Output=%s native=%d hardware=%d level=%d of %d\n",
           stringProperty(d,kAudioObjectPropertyName).UTF8String,nativeVolume(d),m!=nil,m.level,m.maximum);
    if(!m || nativeVolume(d))return 1;
    if(argc==2 && !strcmp(argv[1],"--one-step") && m.level>1) {
        int old=m.level;
        BOOL moved=[m setAndCheck:old-1];
        if(![m refresh] || m.level!=old-1) return 2;
        printf("Readback after decrease: %d\n",m.level);
        BOOL back=[m setAndCheck:old] && [m refresh] && m.level==old;
        printf("Readback after restore: %d\n",m.level);
        return !(moved && back);
    }
    return 0;
}}
