#import "VirtualDisplayBridge.h"
#import <objc/runtime.h>
#include <math.h>

// Private ABI is confined here. Resolve classes and validate every used signature
// before sending typed messages; an incompatible OS fails closed.
@interface NSObject (IsletVirtualAPI)
- (id)initWithDescriptor:(id)descriptor;
- (id)initWithWidth:(unsigned int)width height:(unsigned int)height refreshRate:(double)rate;
- (BOOL)applySettings:(id)settings;
- (unsigned int)displayID;
- (void)setName:(NSString *)name;
- (void)setQueue:(dispatch_queue_t)queue;
- (void)setMaxPixelsWide:(unsigned int)value;
- (void)setMaxPixelsHigh:(unsigned int)value;
- (void)setVendorID:(unsigned int)value;
- (void)setProductID:(unsigned int)value;
- (void)setSerialNum:(unsigned int)value;
- (void)setSerialNumber:(unsigned int)value;
- (void)setSizeInMillimeters:(CGSize)value;
- (void)setHiDPI:(unsigned int)value;
- (void)setModes:(NSArray *)modes;
@end

static BOOL Signature(NSString *name, SEL selector, const char *result, NSArray<NSString *> *args) {
    Method method = class_getInstanceMethod(NSClassFromString(name), selector);
    if (!method) return NO;
    NSMethodSignature *sig = [NSMethodSignature signatureWithObjCTypes:method_getTypeEncoding(method)];
    if (strcmp(sig.methodReturnType, result) || sig.numberOfArguments != args.count + 2) return NO;
    for (NSUInteger i = 0; i < args.count; i++) {
        const char *actual = [sig getArgumentTypeAtIndex:i + 2];
        const char *expected = args[i].UTF8String;
        // Object signatures can carry a quoted class name.
        if (expected[0] == '@' && actual[0] == '@') continue;
        if (strcmp(actual, expected)) return NO;
    }
    return YES;
}

@implementation IsletVirtualDisplay {
    id _display;
}
+ (BOOL)isAvailable {
    NSString *d = @"CGVirtualDisplayDescriptor", *s = @"CGVirtualDisplaySettings";
    for (NSString *name in @[d, s, @"CGVirtualDisplayMode", @"CGVirtualDisplay"]) {
        if (!NSClassFromString(name)) return NO;
    }
    for (NSString *sel in @[@"setMaxPixelsWide:", @"setMaxPixelsHigh:", @"setVendorID:", @"setProductID:", @"setSerialNum:"]) {
        if (!Signature(d, NSSelectorFromString(sel), @encode(void), @[@(@encode(unsigned int))])) return NO;
    }
    return Signature(d, @selector(setName:), @encode(void), @[@"@"]) &&
        Signature(d, @selector(setQueue:), @encode(void), @[@"@"]) &&
        Signature(d, @selector(setSizeInMillimeters:), @encode(void), @[@(@encode(CGSize))]) &&
        Signature(s, @selector(setHiDPI:), @encode(void), @[@(@encode(unsigned int))]) &&
        Signature(s, @selector(setModes:), @encode(void), @[@"@"]) &&
        Signature(@"CGVirtualDisplayMode", @selector(initWithWidth:height:refreshRate:), @encode(id), @[@(@encode(unsigned int)), @(@encode(unsigned int)), @(@encode(double))]) &&
        Signature(@"CGVirtualDisplay", @selector(initWithDescriptor:), @encode(id), @[@"@"]) &&
        Signature(@"CGVirtualDisplay", @selector(applySettings:), @encode(BOOL), @[@"@"]) &&
        Signature(@"CGVirtualDisplay", @selector(displayID), @encode(unsigned int), @[]);
}
- (instancetype)initWithLogicalWidth:(NSUInteger)width height:(NSUInteger)height refreshRate:(double)rate {
    if (width < 640 || width > 3840 || height < 480 || height > 2160 || !isfinite(rate) || rate < 24 || rate > 144) return nil;
    if (!(self = [super init]) || ![IsletVirtualDisplay isAvailable]) return nil;
    @try {
        id descriptor = [[NSClassFromString(@"CGVirtualDisplayDescriptor") alloc] init];
        [descriptor setName:@"Islet HiDPI"];
        [descriptor setQueue:dispatch_get_main_queue()];
        [descriptor setMaxPixelsWide:(unsigned int)width * 2];
        [descriptor setMaxPixelsHigh:(unsigned int)height * 2];
        [descriptor setSizeInMillimeters:CGSizeMake(width * 2 * 25.4 / 220, height * 2 * 25.4 / 220)];
        [descriptor setVendorID:0x4973];
        [descriptor setProductID:0x4c74];
        unsigned int serial = arc4random_uniform(UINT32_MAX - 1) + 1;
        [descriptor setSerialNum:serial];
        if (Signature(@"CGVirtualDisplayDescriptor", @selector(setSerialNumber:), @encode(void), @[@(@encode(unsigned int))])) {
            [descriptor setSerialNumber:serial];
        }
        _display = [[NSClassFromString(@"CGVirtualDisplay") alloc] initWithDescriptor:descriptor];
        id settings = [[NSClassFromString(@"CGVirtualDisplaySettings") alloc] init];
        [settings setHiDPI:1];
        id mode = [[NSClassFromString(@"CGVirtualDisplayMode") alloc] initWithWidth:(unsigned int)width height:(unsigned int)height refreshRate:rate];
        if (!_display || !mode) return nil;
        [settings setModes:@[mode]];
        if (![_display applySettings:settings] || ![_display displayID]) return nil;
    } @catch (NSException *exception) { return nil; }
    return self;
}
- (CGDirectDisplayID)displayID { return [_display displayID]; }
@end
