#import "Keys.h"
#import "Device.h"
#import "Gain.h"
#import <ApplicationServices/ApplicationServices.h>
#import <stdatomic.h>
#import <unistd.h>

extern void showLevel(int, NSString *);
static _Atomic(bool) intercept;
static _Atomic(int) listening;
static CFMachPortRef port;
static dispatch_queue_t worker;
static AudioDeviceID device;
static NSString *uid, *mode, *outputName, *path;
static Monitor *monitor;
static Gain *gain;
static Level volume;
static NSTimeInterval readAt;
static NSMutableArray<NSNumber *> *pending;
static BOOL scheduled;
static unsigned routeVersion;

static void report(NSString *issue) {
    int n=atomic_load(&listening);
    NSDictionary *state=@{@"pid":@(getpid()),@"device":outputName ?: @"None",
        @"control":mode ?: @"Starting",@"level":@(percent(volume)),
        @"mediaKeys":n==2?@"Active":n==1?@"Listen only":@"Waiting for Accessibility",
        @"issue":issue ?: @""};
    NSData *data=[NSJSONSerialization dataWithJSONObject:state options:NSJSONWritingPrettyPrinted error:NULL];
    [data writeToFile:path atomically:YES];
}
static NSString *setting(NSString *s) {return [NSString stringWithFormat:@"%@:%@",s,uid];}
static void forgetRoute(void) {
    atomic_store(&intercept,false);
    [gain stop]; gain=nil; monitor=nil;
    device=0; uid=nil; mode=nil; outputName=nil; volume=(Level){0};
    @synchronized(pending) {[pending removeAllObjects];}
}
static BOOL software(int value) {
    if(value>=100){[gain stop];gain=nil;return YES;}
    if(gain){[gain setPercent:value]; return YES;}
    Gain *g=[Gain new];
    if([g start:device percent:value]) {gain=g;return YES;}
    NSString *reason=[NSString stringWithFormat:@"Core Audio %d. Check System Audio Recording permission.",(int)g.error];
    [g stop]; report(reason);
    showLevel(0,@"Check audio permission");
    return NO;
}
static void selectOutput(void) {
    forgetRoute();
    device=currentOutput();
    outputName=stringProperty(device,kAudioObjectPropertyName);
    uid=stringProperty(device,kAudioDevicePropertyDeviceUID);
    if(!device || !uid.length || !streamCount(device,kAudioObjectPropertyScopeOutput)){
        mode=@"No output"; report(nil);return;
    }
    if(nativeVolume(device)){
        mode=@"macOS";report(nil);return;
    }
    monitor=[Monitor monitorFor:device];
    if(currentOutput()!=device) return;
    NSUserDefaults *defaults=NSUserDefaults.standardUserDefaults;
    int saved=(int)[defaults integerForKey:setting(@"last")];
    int max=monitor ? monitor.maximum : 100;
    volume=(Level){monitor ? monitor.level : 100,max,saved>0 && saved<=max?saved:MAX(1,max/10)};
    mode=monitor ? @"Display hardware" : @"Software (standby)";
    readAt=NSProcessInfo.processInfo.systemUptime;
    atomic_store(&intercept,true);
    if(!monitor && [defaults objectForKey:setting(@"software")]) {
        int v=(int)[defaults integerForKey:setting(@"software")];
        if(v>=0 && v<100){
            if(!software(v))return;
            volume.value=v;
            mode=@"Software";
        }
    }
    report(nil);
}
static void outputChanged(void) {
    unsigned version=++routeVersion; // called only on worker
    forgetRoute();
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW,250*NSEC_PER_MSEC),worker,^{
        if(routeVersion==version) selectOutput();
    });
}
static void useSoftware(void) {
    monitor=nil;
    mode=@"Software (standby)";
    volume=(Level){100,100,100};
}
static void adjust(NSArray<NSNumber *> *batch) {
    if(!device || currentOutput()!=device || nativeVolume(device)) {outputChanged();return;}
    if(monitor && NSProcessInfo.processInfo.systemUptime-readAt>1.2) {
        if([monitor refresh]){
            volume.value=monitor.level;volume.maximum=monitor.maximum;
        }else useSoftware();
    }
    Level next=volume;
    for(NSNumber *n in batch) step(&next,n.intValue&255,(n.intValue&256)!=0);
    if(monitor && ![monitor setAndCheck:next.value]){
        // An output that answers reads may still reject gain writes. Avoid
        // multiplying hardware and software gain on a successful write.
        if(currentOutput()!=device) {outputChanged();return;}
        if([monitor refresh] && monitor.level!=volume.value){
            next.value=monitor.level;
        }else{
            useSoftware(); next=volume;
            for(NSNumber *n in batch)step(&next,n.intValue&255,(n.intValue&256)!=0);
        }
    }
    readAt=NSProcessInfo.processInfo.systemUptime;
    if(currentOutput()!=device){outputChanged();return;}
    NSUserDefaults *defaults=NSUserDefaults.standardUserDefaults;
    if(!monitor) {
        if(!software(next.value))return;
        mode=gain?@"Software":@"Software (standby)";
        [defaults setInteger:next.value forKey:setting(@"software")];
    }
    if(next.saved>0) [defaults setInteger:next.saved forKey:setting(@"last")];
    volume=next;
    showLevel(percent(volume),nil);
    report(nil);
}
static void drain(void) {
    @autoreleasepool {
        NSArray *batch;
        @synchronized(pending) {
            if(!pending.count) {scheduled=NO;return;}
            batch=[pending copy];[pending removeAllObjects];
        }
        adjust(batch);
        dispatch_async(worker,^{drain();});
    }
}
static void enqueue(Press key) {
    @synchronized(pending) {
        [pending addObject:@(key.code|(key.fine?256:0))];
        if(!scheduled){scheduled=YES;dispatch_async(worker,^{drain();});}
    }
}
static CGEventRef mediaKey(CGEventTapProxy proxy,CGEventType type,CGEventRef event,void *ctx) {
    if(type==kCGEventTapDisabledByTimeout || type==kCGEventTapDisabledByUserInput){
        if(port) CGEventTapEnable(port,true);
        return event;
    }
    if(type!=NX_SYSDEFINED || !atomic_load(&intercept))return event;
    @autoreleasepool {
        NSEvent *e=[NSEvent eventWithCGEvent:event]; Press key;
        if(!e || e.type!=NSEventTypeSystemDefined ||
           !parsePress(e.subtype,e.data1,e.modifierFlags,&key))return event;
        if(key.down && (!key.repeat || key.code!=NX_KEYTYPE_MUTE)) enqueue(key);
        return atomic_load(&listening)==2 ? NULL : event;
    }
}
static void startKeys(void) {
    if(port && CFMachPortIsValid(port)){CGEventTapEnable(port,true);return;}
    if(port){CFRelease(port);port=NULL;}
    int level=2;
    port=CGEventTapCreate(kCGSessionEventTap,kCGHeadInsertEventTap,kCGEventTapOptionDefault,
                          CGEventMaskBit(NX_SYSDEFINED),mediaKey,NULL);
    if(!port){
        level=1;
        port=CGEventTapCreate(kCGSessionEventTap,kCGHeadInsertEventTap,kCGEventTapOptionListenOnly,
                              CGEventMaskBit(NX_SYSDEFINED),mediaKey,NULL);
    }
    if(port) {
        CFRunLoopSourceRef src=CFMachPortCreateRunLoopSource(NULL,port,0);
        CFRunLoopAddSource(CFRunLoopGetMain(),src,kCFRunLoopCommonModes);
        CFRelease(src);
        CGEventTapEnable(port,true);
        atomic_store(&listening,level);
    }else{
        atomic_store(&listening,0);
        NSUserDefaults *prefs=NSUserDefaults.standardUserDefaults;
        if(![prefs boolForKey:@"offeredAccess"]) {
            [prefs setBool:YES forKey:@"offeredAccess"];
            AXIsProcessTrustedWithOptions((__bridge CFDictionaryRef)@{(__bridge NSString *)kAXTrustedCheckOptionPrompt:@YES});
        }
    }
    dispatch_async(worker,^{report(nil);});
}
@interface Agent:NSObject<NSApplicationDelegate>
@end
@implementation Agent
- (void)applicationDidFinishLaunching:(NSNotification *)note {
    NSString *support=NSSearchPathForDirectoriesInDomains(NSApplicationSupportDirectory,NSUserDomainMask,YES).firstObject;
    NSString *dir=[support stringByAppendingPathComponent:@"Volume Keys"];
    [NSFileManager.defaultManager createDirectoryAtPath:dir withIntermediateDirectories:YES attributes:nil error:nil];
    path=[dir stringByAppendingPathComponent:@"status.json"];
    pending=[NSMutableArray array];
    worker=dispatch_queue_create("local.evan.volumekeys.output",DISPATCH_QUEUE_SERIAL);
    startKeys();
    AudioObjectPropertyAddress route={kAudioHardwarePropertyDefaultOutputDevice,kAudioObjectPropertyScopeGlobal,0};
    AudioObjectAddPropertyListenerBlock(kAudioObjectSystemObject,&route,worker,
        ^(UInt32 count,const AudioObjectPropertyAddress *p){outputChanged();});
    dispatch_async(worker,^{selectOutput();});
    NSNotificationCenter *nc=NSWorkspace.sharedWorkspace.notificationCenter;
    for(NSString *name in @[NSWorkspaceDidWakeNotification,NSWorkspaceSessionDidBecomeActiveNotification,
                             NSWorkspaceScreensDidWakeNotification]){
        [nc addObserverForName:name object:nil queue:NSOperationQueue.mainQueue usingBlock:^(NSNotification *n){
            startKeys();dispatch_async(worker,^{outputChanged();});
        }];
    }
    [nc addObserverForName:NSWorkspaceSessionDidResignActiveNotification object:nil
                     queue:NSOperationQueue.mainQueue usingBlock:^(NSNotification *n){
        dispatch_async(worker,^{++routeVersion;forgetRoute();});
    }];
    if(!port){
        [nc addObserverForName:NSWorkspaceDidActivateApplicationNotification object:nil
                         queue:NSOperationQueue.mainQueue usingBlock:^(NSNotification *n){
            if(!port && AXIsProcessTrusted()) startKeys();
        }];
    }
}
- (void)applicationWillTerminate:(NSNotification *)note {
    if(port)CGEventTapEnable(port,false);
    dispatch_sync(worker,^{forgetRoute();});
}
@end
int main(void) { @autoreleasepool {
    NSApplication *app=NSApplication.sharedApplication;
    app.activationPolicy=NSApplicationActivationPolicyAccessory;
    __attribute__((objc_precise_lifetime)) Agent *delegate=[Agent new];
    app.delegate=delegate;
    [app run];
    (void)delegate;
    return 0;
}}
