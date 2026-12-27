// Fix Helium's native Save -> resetLoopTimer race with active GCD timers.
#import <UIKit/UIKit.h>
#import <objc/runtime.h>
#import <objc/message.h>
#import <dispatch/dispatch.h>

@interface UIViewController (HePa)
@end

@interface HUDRootViewController : UIViewController
@end

@interface HUDRootViewController (HFWeatherTimerFix)
- (void)hf_resetLoopTimer;
@end

@implementation HUDRootViewController (HFWeatherTimerFix)
- (void)hf_resetLoopTimer {
    Class ezClass = objc_getClass("EZTimer");
    if (ezClass) {
        id ez = ((id (*)(id, SEL))objc_msgSend)((id)ezClass, sel_registerName("shareInstance"));
        NSMutableDictionary *timers = [ez valueForKey:@"timers"];
        NSMutableDictionary *flags = [ez valueForKey:@"timersFlags"];
        if ([timers isKindOfClass:[NSMutableDictionary class]]) {
            for (NSString *key in [timers.allKeys copy]) {
                if (![key isKindOfClass:[NSString class]] || ![key hasPrefix:@"labelview"]) continue;
                id val = timers[key];
                if (val) dispatch_source_cancel((dispatch_source_t)val);
                [timers removeObjectForKey:key];
                if ([flags isKindOfClass:[NSMutableDictionary class]]) [flags removeObjectForKey:key];
            }
        }
    }
    [self hf_resetLoopTimer];
}
@end

__attribute__((constructor)) static void HeliumTimerFixInit(void) {
    @autoreleasepool {
        Class cls = objc_getClass("HUDRootViewController");
        if (!cls) return;
        SEL orig = sel_registerName("resetLoopTimer");
        SEL repl = sel_registerName("hf_resetLoopTimer");
        Method a = class_getInstanceMethod(cls, orig);
        Method b = class_getInstanceMethod(cls, repl);
        if (a && b) method_exchangeImplementations(a, b);
    }
}
