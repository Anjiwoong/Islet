#import <Foundation/Foundation.h>
#import <CoreGraphics/CoreGraphics.h>

NS_ASSUME_NONNULL_BEGIN
/// No private class is statically linked. Availability checks never create a display.
@interface IsletVirtualDisplay : NSObject
+ (BOOL)isAvailable;
- (nullable instancetype)initWithLogicalWidth:(NSUInteger)width height:(NSUInteger)height refreshRate:(double)rate;
@property(nonatomic, readonly) CGDirectDisplayID displayID;
@end
NS_ASSUME_NONNULL_END
