// A lighter copy of a recording for sending: 720p in H.264 with ordinary colours, which any phone, browser or chat can play
#import <Foundation/Foundation.h>

@interface Lighter : NSObject
@property (atomic, readonly) double progress;                                             // 0…1
- (void)copy:(NSString *)from to:(NSString *)to done:(void (^)(BOOL ok, NSError *e))done; // answers on the main thread
- (void)cancel;                                                                           // done gets NO without an error
@end
