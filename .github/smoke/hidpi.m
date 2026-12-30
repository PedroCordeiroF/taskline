#import <Foundation/Foundation.h>
#import <CoreGraphics/CoreGraphics.h>
@interface CGVirtualDisplayDescriptor : NSObject
@property(retain) dispatch_queue_t queue;
@property(retain) NSString *name;
@property unsigned int maxPixelsWide, maxPixelsHigh, productID, vendorID, serialNum;
@property CGSize sizeInMillimeters;
@end
@interface CGVirtualDisplayMode : NSObject
- (instancetype)initWithWidth:(unsigned int)w height:(unsigned int)h refreshRate:(double)r;
@end
@interface CGVirtualDisplaySettings : NSObject
@property unsigned int hiDPI;
@property(retain) NSArray *modes;
@end
@interface CGVirtualDisplay : NSObject
@property(readonly) unsigned int displayID;
- (instancetype)initWithDescriptor:(CGVirtualDisplayDescriptor *)d;
- (BOOL)applySettings:(CGVirtualDisplaySettings *)s;
@end

int main(void) {
  @autoreleasepool {
    CGVirtualDisplayDescriptor *d = [[NSClassFromString(@"CGVirtualDisplayDescriptor") alloc] init];
    d.queue = dispatch_get_main_queue();
    d.name = @"smoke";
    d.maxPixelsWide = 3840; d.maxPixelsHigh = 2160;
    d.sizeInMillimeters = CGSizeMake(600, 340);
    d.productID = 1; d.vendorID = 0x1234; d.serialNum = 1;
    CGVirtualDisplay *display = [[NSClassFromString(@"CGVirtualDisplay") alloc] initWithDescriptor:d];
    CGVirtualDisplaySettings *s = [[NSClassFromString(@"CGVirtualDisplaySettings") alloc] init];
    s.hiDPI = 1;
    s.modes = @[[[NSClassFromString(@"CGVirtualDisplayMode") alloc] initWithWidth:1920 height:1080 refreshRate:60]];
    BOOL ok = [display applySettings:s];
    CGDirectDisplayID vid = display.displayID;
    sleep(3);
    CGDirectDisplayID old = CGMainDisplayID();
    CGDisplayConfigRef cfg;
    CGBeginDisplayConfiguration(&cfg);
    CGConfigureDisplayOrigin(cfg, vid, 0, 0);
    if (old != vid) CGConfigureDisplayOrigin(cfg, old, 1920, 0);
    NSDictionary *opts = @{(__bridge NSString *)kCGDisplayShowDuplicateLowResolutionModes: @YES};
    NSArray *modes = CFBridgingRelease(CGDisplayCopyAllDisplayModes(vid, (__bridge CFDictionaryRef)opts));
    for (id m in modes) {
      CGDisplayModeRef mode = (__bridge CGDisplayModeRef)m;
      if (CGDisplayModeGetWidth(mode) == 1920 && CGDisplayModeGetPixelWidth(mode) == 3840) {
        CGConfigureDisplayWithDisplayMode(cfg, vid, mode, NULL);
        break;
      }
    }
    CGError e = CGCompleteDisplayConfiguration(cfg, kCGConfigureForSession);
    printf("virtual=%u ok=%d err=%d main=%u\n", vid, ok, e, CGMainDisplayID());
    fflush(stdout);
    CFRunLoopRun();
  }
}
