#import <AppKit/AppKit.h>
#import <IOKit/hidsystem/ev_keymap.h>

typedef struct { int code; BOOL down, repeat, fine; } Press;
static inline BOOL parsePress(int subtype, NSInteger data, NSEventModifierFlags modifiers, Press *key) {
    if(subtype!=8) return NO;
    int code=(data>>16)&0xffff, state=(data>>8)&0xff;
    if(code!=NX_KEYTYPE_SOUND_UP && code!=NX_KEYTYPE_SOUND_DOWN && code!=NX_KEYTYPE_MUTE) return NO;
    if(state!=0xa && state!=0xb) return NO;
    BOOL option=(modifiers & NSEventModifierFlagOption)!=0;
    if(option && !(modifiers & NSEventModifierFlagShift))return NO;
    *key=(Press){code,state==0xa,(data&1)!=0,option};
    return YES;
}
typedef struct { int value, maximum, saved; } Level;
static inline int percent(Level vol) { return vol.maximum ? (int)lround(vol.value*100./vol.maximum) : 0; }
static inline void step(Level *v, int code, BOOL fine) {
    if(code==NX_KEYTYPE_MUTE) {
        if(v->value){v->saved=v->value; v->value=0;}
        else v->value=MIN(v->maximum,MAX(1,v->saved));
        return;
    }
    int amount=fine ? 1 : MAX(1,(int)lround(v->maximum/20.0));
    v->value=MAX(0,MIN(v->maximum,v->value+(code==NX_KEYTYPE_SOUND_UP?amount:-amount)));
    if(v->value)v->saved=v->value;
}
