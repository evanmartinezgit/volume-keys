#import <AppKit/AppKit.h>
#import <QuartzCore/QuartzCore.h>

// A single nonactivating panel, created lazily. No space in the Dock or menu bar.
void showLevel(int value, NSString *message) {
    dispatch_async(dispatch_get_main_queue(), ^{
        static NSPanel *window;
        static NSTextField *label;
        static NSImageView *icon;
        static CALayer *track,*fill;
        static unsigned generation;
        if(!window){
            window=[[NSPanel alloc] initWithContentRect:NSMakeRect(0,0,230,40)
                styleMask:NSWindowStyleMaskBorderless|NSWindowStyleMaskNonactivatingPanel
                backing:NSBackingStoreBuffered defer:NO];
            window.backgroundColor=NSColor.clearColor;
            window.opaque=NO; window.hasShadow=NO; window.ignoresMouseEvents=YES;
            window.hidesOnDeactivate=NO; window.level=NSStatusWindowLevel+1;
            window.collectionBehavior=NSWindowCollectionBehaviorCanJoinAllSpaces|
                NSWindowCollectionBehaviorFullScreenAuxiliary|NSWindowCollectionBehaviorIgnoresCycle|
                NSWindowCollectionBehaviorTransient;
            NSView *view=window.contentView;
            view.wantsLayer=YES;
            view.layer.cornerRadius=20;
            view.layer.backgroundColor=[NSColor colorWithWhite:0.06 alpha:.89].CGColor;
            view.layer.borderWidth=.75;
            view.layer.borderColor=[NSColor colorWithWhite:1 alpha:.2].CGColor;
            icon=[[NSImageView alloc] initWithFrame:NSMakeRect(12,9,24,22)];
            icon.contentTintColor=NSColor.whiteColor;
            [view addSubview:icon];
            label=[NSTextField labelWithString:@""];
            label.font=[NSFont monospacedDigitSystemFontOfSize:12 weight:NSFontWeightSemibold];
            label.textColor=NSColor.whiteColor;
            [view addSubview:label];
            track=[CALayer layer]; track.frame=CGRectMake(46,17,124,6); track.cornerRadius=3;
            track.backgroundColor=[NSColor colorWithWhite:1 alpha:.24].CGColor;
            [view.layer addSublayer:track];
            fill=[CALayer layer]; fill.cornerRadius=3;
            fill.backgroundColor=NSColor.whiteColor.CGColor; [track addSublayer:fill];
        }
        [CATransaction begin]; [CATransaction setDisableActions:YES];
        track.hidden=message!=nil;
        fill.frame=CGRectMake(0,0,124*value/100.,6);
        label.frame=message?NSMakeRect(42,12,183,17):NSMakeRect(173,12,44,17);
        label.alignment=message?NSTextAlignmentLeft:NSTextAlignmentRight;
        label.stringValue=message ?: [NSString stringWithFormat:@"%d%%",value];
        NSString *symbol=message?@"exclamationmark.circle":!value?@"speaker.slash.fill":
                           value<34?@"speaker.wave.1.fill":value<67?@"speaker.wave.2.fill":@"speaker.wave.3.fill";
        icon.image=[NSImage imageWithSystemSymbolName:symbol accessibilityDescription:nil];
        [CATransaction commit];
        NSRect screen=NSScreen.mainScreen.visibleFrame;
        [window setFrameOrigin:NSMakePoint(round(NSMidX(screen)-115),NSMaxY(screen)-56)];
        window.alphaValue=1; [window orderFrontRegardless];
        unsigned ticket=++generation;
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW,message?2*NSEC_PER_SEC:850*NSEC_PER_MSEC),dispatch_get_main_queue(),^{
            if(ticket==generation) [window orderOut:nil];
        });
    });
}
