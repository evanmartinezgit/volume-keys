#import "Keys.h"
#import "Gain.h"
#include <assert.h>

int main(void) {@autoreleasepool {
    Press button={0};
    assert(parsePress(8,NX_KEYTYPE_SOUND_DOWN<<16|0xa00,0,&button));
    assert(button.down && !button.repeat && !button.fine && button.code==NX_KEYTYPE_SOUND_DOWN);
    assert(parsePress(8,0xb00,0,&button) && !button.down);
    assert(!parsePress(8,NX_KEYTYPE_PLAY<<16|0xa00,0,&button));
    assert(!parsePress(4,0xa00,0,&button));
    assert(!parsePress(8,0xa00,NSEventModifierFlagOption,&button));
    assert(parsePress(8,0xa01,NSEventModifierFlagShift|NSEventModifierFlagOption,&button) && button.fine && button.repeat);
    Level level={30,100,30};
    step(&level,NX_KEYTYPE_SOUND_DOWN,NO); assert(level.value==25);
    step(&level,NX_KEYTYPE_MUTE,NO); assert(level.value==0);
    step(&level,NX_KEYTYPE_MUTE,NO); assert(level.value==25);
    step(&level,NX_KEYTYPE_SOUND_UP,YES);assert(level.value==26);
    for(int i=0;i<10;i++)step(&level,NX_KEYTYPE_SOUND_DOWN,NO);
    assert(!level.value);
    for(int i=0;i<30;i++)step(&level,NX_KEYTYPE_SOUND_UP,NO);
    assert(level.value==100);
    level=(Level){6,20,6};
    step(&level,NX_KEYTYPE_SOUND_UP,NO);assert(percent(level)==35);
    step(&level,NX_KEYTYPE_MUTE,NO);step(&level,NX_KEYTYPE_MUTE,NO);assert(level.value==7);
    printf("PASS: media-key filtering, repeats, fine adjustment, mute restore, limits and non-100 scales\n");
    float in[]={1,-1,.5,-.5}, out[6]={1,1,1,1,1,1};
    AudioBufferList src={1,{{2,sizeof in,in}}},dst={1,{{2,sizeof out,out}}};
    applyGain(&src,0,&dst,.25,.25);
    assert(out[0]==.25 && out[1]==-.25 && out[2]==.125 && out[3]==-.125 && !out[4] && !out[5]);
    applyGain(&src,0,&dst,1,0);
    assert(out[0]==.5 && out[1]==-.5 && !out[2] && !out[3]);
    applyGain(&src,0,&dst,0,0);
    for(int i=0;i<6;i++)assert(out[i]==0);
    struct {UInt32 count; AudioBuffer buf[2];} duplex={2,{{2,sizeof out,out},{2,sizeof in,in}}};
    applyGain((AudioBufferList *)&duplex,1,&dst,1,1);
    assert(out[0]==1 && out[1]==-1 && out[2]==.5 && out[3]==-.5);
    applyGain(&src,1,&dst,1,1);
    for(int i=0;i<6;i++)assert(out[i]==0);
    printf("PASS: software gain, stereo ramp, mute, physical-input bypass and buffer boundaries\n");
}}
