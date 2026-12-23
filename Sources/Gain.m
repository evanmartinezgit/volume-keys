#import <CoreAudio/CATapDescription.h>
#import <CoreAudio/AudioHardwareTapping.h>
#import "Gain.h"
#import "Device.h"
#import <stdatomic.h>
#import <unistd.h>
#import <stddef.h>

typedef struct {
    UInt32 offset;
    _Atomic(float) target;
    float previous;
} Mix;

// The callback only touches owned tap buffers and uses no Obj-C, allocation,
// locks, file access, or calls back into HAL. Ramp changes over one buffer.
void applyGain(const AudioBufferList *in, UInt32 first, AudioBufferList *out, float a, float b) {
    if(!out)return;
    for(UInt32 i=0;i<out->mNumberBuffers;i++){
        AudioBuffer *dst=&out->mBuffers[i];
        if(!dst->mData) continue;
        if(!in || first+i>=in->mNumberBuffers || !in->mBuffers[first+i].mData ||
           !dst->mNumberChannels || in->mBuffers[first+i].mNumberChannels!=dst->mNumberChannels){
            memset(dst->mData,0,dst->mDataByteSize);
            continue;
        }
        const AudioBuffer *src=&in->mBuffers[first+i];
        float *to=dst->mData;
        const float *from=src->mData;
        UInt32 n=MIN(src->mDataByteSize,dst->mDataByteSize)/sizeof(float);
        UInt32 channels=dst->mNumberChannels;
        n-=n%channels;
        if(a==b){
            for(UInt32 j=0;j<n;j++) to[j]=from[j]*b;
        } else if(n) {
            float delta=(b-a)*channels/n;
            for(UInt32 f=0;f<n;f+=channels){
                float gain=(f+channels==n)?b:(a+delta*(1+f/channels));
                for(UInt32 c=0;c<channels;c++) to[f+c]=from[f+c]*gain;
            }
        }
        if(n*sizeof(float)<dst->mDataByteSize)
            memset(to+n,0,dst->mDataByteSize-n*sizeof(float));
    }
}
static OSStatus render(AudioDeviceID device, const AudioTimeStamp *now,
                       const AudioBufferList *in, const AudioTimeStamp *inputTime,
                       AudioBufferList *out, const AudioTimeStamp *outputTime, void *ctx) {
    Mix *mix=ctx;
    float target=atomic_load_explicit(&mix->target,memory_order_relaxed);
    applyGain(in,mix->offset,out,mix->previous,target);
    mix->previous=target;
    return noErr;
}

@implementation Gain {
    AudioDeviceID _aggregate;
    NSMutableArray<NSNumber *> *_taps;
    AudioDeviceIOProcID _proc;
    Mix _mix;
}
- (void)setPercent:(int)percent {
    float value=MAX(0,MIN(percent,100))/100.f;
    atomic_store_explicit(&_mix.target,value*value,memory_order_relaxed);
}
- (void)stop {
    if(_proc) {
        AudioDeviceStop(_aggregate,_proc);
        AudioDeviceDestroyIOProcID(_aggregate,_proc);
        _proc=NULL;
    }
    if(_aggregate) AudioHardwareDestroyAggregateDevice(_aggregate);
    _aggregate=0;
    for(NSNumber *tap in _taps) AudioHardwareDestroyProcessTap(tap.unsignedIntValue);
    _taps=nil;
}
- (void)dealloc { [self stop]; }
- (BOOL)fail:(OSStatus)err {
    _error=err ?: kAudioHardwareUnspecifiedError;
    [self stop];
    return NO;
}
- (BOOL)start:(AudioDeviceID)device percent:(int)percent {
    [self stop];
    NSString *uid=stringProperty(device,kAudioDevicePropertyDeviceUID);
    UInt32 streams=streamCount(device,kAudioObjectPropertyScopeOutput);
    if(!uid.length || !streams || device!=currentOutput() || nativeVolume(device))
        return [self fail:kAudioHardwareBadDeviceError];
    pid_t pid=getpid(); AudioObjectID selfID=0; UInt32 size=sizeof selfID;
    AudioObjectPropertyAddress pidAddr={kAudioHardwarePropertyTranslatePIDToProcessObject,kAudioObjectPropertyScopeGlobal,0};
    OSStatus err=AudioObjectGetPropertyData(kAudioObjectSystemObject,&pidAddr,sizeof pid,&pid,&size,&selfID);
    if(err || !selfID) return [self fail:err];

    _taps=[NSMutableArray array];
    NSMutableArray *descriptors=[NSMutableArray array];
    for(UInt32 i=0;i<streams;i++) {
        CATapDescription *desc=[[CATapDescription alloc] initExcludingProcesses:@[@(selfID)]
                                                               andDeviceUID:uid withStream:i];
        desc.name=@"Volume Keys";
        desc.privateTap=YES;
        desc.muteBehavior=CATapMutedWhenTapped;
        AudioObjectID tap=0;
        err=AudioHardwareCreateProcessTap(desc,&tap);
        if(err || !tap) return [self fail:err];
        [_taps addObject:@(tap)];
        NSString *tid=stringProperty(tap,kAudioTapPropertyUID);
        AudioStreamBasicDescription format={0}; size=sizeof format;
        AudioObjectPropertyAddress fmt={kAudioTapPropertyFormat,kAudioObjectPropertyScopeGlobal,0};
        err=AudioObjectGetPropertyData(tap,&fmt,0,NULL,&size,&format);
        if(err || !tid.length || format.mFormatID!=kAudioFormatLinearPCM ||
           !(format.mFormatFlags & kAudioFormatFlagIsFloat) || format.mBitsPerChannel!=32)
            return [self fail:err ?: kAudioDeviceUnsupportedFormatError];
        [descriptors addObject:@{@kAudioSubTapUIDKey:tid,@kAudioSubTapDriftCompensationKey:@YES}];
    }
    NSDictionary *cfg=@{
        @kAudioAggregateDeviceNameKey:@"Volume Keys (private)",
        @kAudioAggregateDeviceUIDKey:NSUUID.UUID.UUIDString,
        @kAudioAggregateDeviceMainSubDeviceKey:uid,
        @kAudioAggregateDeviceSubDeviceListKey:@[@{@kAudioSubDeviceUIDKey:uid}],
        @kAudioAggregateDeviceIsPrivateKey:@YES, @kAudioAggregateDeviceIsStackedKey:@NO,
        @kAudioAggregateDeviceTapAutoStartKey:@NO, @kAudioAggregateDeviceTapListKey:descriptors
    };
    err=AudioHardwareCreateAggregateDevice((__bridge CFDictionaryRef)cfg,&_aggregate);
    if(err || !_aggregate) return [self fail:err];
    UInt32 hardwareIn=streamCount(device,kAudioObjectPropertyScopeInput);
    UInt32 inputs=streamCount(_aggregate,kAudioObjectPropertyScopeInput);
    if(inputs!=hardwareIn+streams || streamCount(_aggregate,kAudioObjectPropertyScopeOutput)!=streams)
        return [self fail:kAudioDeviceUnsupportedFormatError];
    [self setPercent:percent];
    _mix.offset=hardwareIn;
    _mix.previous=atomic_load(&_mix.target);
    err=AudioDeviceCreateIOProcID(_aggregate,render,&_mix,&_proc);
    if(err) return [self fail:err];
    if(hardwareIn) {
        // HAL lists subdevice inputs first, then output taps. Disable all
        // physical input streams. Never route a mic to speakers.
        UInt32 bytes=(UInt32)offsetof(AudioHardwareIOProcStreamUsage,mStreamIsOn)+inputs*sizeof(UInt32);
        AudioHardwareIOProcStreamUsage *use=calloc(1,bytes);
        if(!use) return [self fail:kAudioHardwareUnspecifiedError];
        use->mIOProc=(void *)_proc;
        use->mNumberStreams=inputs;
        for(UInt32 i=hardwareIn;i<inputs;i++) use->mStreamIsOn[i]=1;
        AudioObjectPropertyAddress p={kAudioDevicePropertyIOProcStreamUsage,kAudioObjectPropertyScopeInput,0};
        err=AudioObjectSetPropertyData(_aggregate,&p,0,NULL,bytes,use);
        free(use);
        if(err) return [self fail:err];
    }
    if(currentOutput()!=device) return [self fail:kAudioHardwareBadDeviceError];
    err=AudioDeviceStart(_aggregate,_proc);
    if(err)return [self fail:err];
    _error=0;
    return YES;
}
@end
