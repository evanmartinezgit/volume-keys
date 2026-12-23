#import "Device.h"
#import <AudioToolbox/AudioToolbox.h>
#import <IOKit/IOKitLib.h>
#import <dlfcn.h>
#import <unistd.h>

static const AudioObjectPropertyScope outScope=kAudioObjectPropertyScopeOutput;
UInt32 numberProperty(AudioObjectID obj, AudioObjectPropertySelector sel) {
    AudioObjectPropertyAddress p={sel,kAudioObjectPropertyScopeGlobal,0};
    UInt32 n=0, size=sizeof(n);
    return AudioObjectGetPropertyData(obj,&p,0,NULL,&size,&n)==noErr ? n : 0;
}
AudioDeviceID currentOutput(void) {
    return numberProperty(kAudioObjectSystemObject,kAudioHardwarePropertyDefaultOutputDevice);
}
NSString *stringProperty(AudioObjectID obj, AudioObjectPropertySelector sel) {
    AudioObjectPropertyAddress p={sel,kAudioObjectPropertyScopeGlobal,0};
    CFStringRef s=NULL; UInt32 size=sizeof(s);
    if(AudioObjectGetPropertyData(obj,&p,0,NULL,&size,&s)!=noErr) return nil;
    return CFBridgingRelease(s);
}
UInt32 streamCount(AudioDeviceID device, AudioObjectPropertyScope scope) {
    AudioObjectPropertyAddress p={kAudioDevicePropertyStreams,scope,0};
    UInt32 size=0;
    if(AudioObjectGetPropertyDataSize(device,&p,0,NULL,&size)!=noErr) return 0;
    return size/sizeof(AudioStreamID);
}
static BOOL writable(AudioDeviceID device, AudioObjectPropertySelector sel, UInt32 ch) {
    AudioObjectPropertyAddress p={sel,outScope,ch};
    Boolean yes=false;
    return AudioObjectHasProperty(device,&p) &&
           AudioObjectIsPropertySettable(device,&p,&yes)==noErr && yes;
}
BOOL nativeVolume(AudioDeviceID device) {
    if(!device || writable(device,kAudioHardwareServiceDeviceProperty_VirtualMainVolume,0)
       || writable(device,kAudioDevicePropertyVolumeScalar,0)) return YES;
    // Some interfaces expose separate level controls on L and R.
    return writable(device,kAudioDevicePropertyVolumeScalar,1)
        && writable(device,kAudioDevicePropertyVolumeScalar,2);
}
BOOL displayAudio(AudioDeviceID device) {
    UInt32 t=numberProperty(device,kAudioDevicePropertyTransportType);
    return t==kAudioDeviceTransportTypeDisplayPort || t==kAudioDeviceTransportTypeHDMI;
}

// The undocumented Apple Silicon AV entry points can disappear on an OS update.
// Fall back to software if any is missing. All I2C work runs off the event thread.
typedef CFTypeRef (*OpenService)(CFAllocatorRef,io_service_t);
typedef IOReturn (*Transfer)(CFTypeRef,uint32_t,uint32_t,void *,uint32_t);
static OpenService openService;
static Transfer readBus, writeBus;
static BOOL loadAV(void) {
    static dispatch_once_t once;
    dispatch_once(&once,^{
        openService=dlsym(RTLD_DEFAULT,"IOAVServiceCreateWithService");
        readBus=dlsym(RTLD_DEFAULT,"IOAVServiceReadI2C");
        writeBus=dlsym(RTLD_DEFAULT,"IOAVServiceWriteI2C");
    });
    return openService && readBus && writeBus;
}
static NSString *displayName(CFTypeRef service) {
    uint8_t edid[128]={0}, sum=0;
    if(readBus(service,0x50,0,edid,sizeof edid)) return nil;
    for(int i=0;i<128;i++) sum+=edid[i];
    const uint8_t header[]={0,255,255,255,255,255,255,0};
    if(sum || memcmp(edid,header,8)) return nil;
    for(int i=54;i<126;i+=18) {
        if(!edid[i] && !edid[i+1] && edid[i+3]==0xfc) {
            char text[14]={0}; memcpy(text,edid+i+5,13);
            return [@(text) stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
        }
    }
    return nil;
}
@implementation Monitor {
    CFTypeRef _service;
    AudioDeviceID _device;
}
+ (instancetype)monitorFor:(AudioDeviceID)device {
    if(!displayAudio(device) || !loadAV()) return nil;
    NSString *name=stringProperty(device,kAudioObjectPropertyName);
    if(!name.length) return nil;
    io_iterator_t iter=0;
    if(IOServiceGetMatchingServices(kIOMainPortDefault,IOServiceMatching("DCPAVServiceProxy"),&iter))return nil;
    io_service_t node; Monitor *match=nil; int candidates=0;
    while((node=IOIteratorNext(iter))){
        NSString *location=CFBridgingRelease(IORegistryEntryCreateCFProperty(node,CFSTR("Location"),NULL,0));
        CFTypeRef service=[location isEqual:@"External"] ? openService(NULL,node) : NULL;
        IOObjectRelease(node);
        if(!service) continue;
        NSString *model=displayName(service);
        if(model.length && [model caseInsensitiveCompare:name]==NSOrderedSame) {
            candidates++;
            match=[Monitor new]; match->_service=service; match->_device=device;
        } else CFRelease(service);
    }
    IOObjectRelease(iter);
    // Never pick an arbitrary screen when two displays advertise the same name.
    return candidates==1 && [match refresh] ? match : nil;
}
- (void)dealloc { if(_service) CFRelease(_service); }
- (BOOL)refresh {
    for(int i=0;i<3;i++){
        if(currentOutput()!=_device) return NO;
        uint8_t q[]={0x82,0x01,0x62,0x6e^0x51^0x82^0x01^0x62}, r[11]={0}, checksum=0x50;
        if(i) usleep(40000);
        if(writeBus(_service,0x37,0x51,q,sizeof q)) continue;
        usleep(45000+i*20000);
        if(readBus(_service,0x37,0,r,sizeof r)) continue;
        for(int j=0;j<11;j++) checksum^=r[j];
        int max=r[6]*256+r[7], level=r[8]*256+r[9];
        if(checksum || r[0]!=0x6e || r[1]!=0x88 || r[2]!=2 || r[3] || r[4]!=0x62 ||
           !max || max>10000 || level>max) continue;
        _maximum=max; _level=level;
        return YES;
    }
    return NO;
}
- (BOOL)setAndCheck:(int)value {
    if(value<0 || value>_maximum || currentOutput()!=_device) return NO;
    if(value==_level) return YES;
    // MCCS Set VCP feature. The only writable register is speaker volume (0x62).
    uint8_t tx[]={0x84,0x03,0x62,value>>8,value&255,0x6e^0x51};
    for(int j=0;j<5;j++) tx[5]^=tx[j];
    for(int retry=0;retry<2;retry++){
        if(currentOutput()!=_device) return NO;
        if(writeBus(_service,0x37,0x51,tx,sizeof tx)) continue;
        usleep(40000);
        if([self refresh] && _level==value) return YES;
    }
    return NO;
}
@end
