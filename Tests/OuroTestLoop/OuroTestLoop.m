// Keeps a Mac test run going until its tests end, whatever they do to AppKit (#865). Swift Testing leaves the main thread in one
// run loop. Starting the app, or following a click, stops the loop around it, and when that was the outermost one the process
// ended with exit code 0 and tests unfinished. So the app's events run in a loop inside that one, which starts before any test
// and never ends: a stop ends one turn of it.
#import <TargetConditionals.h>
#if TARGET_OS_OSX
#import <AppKit/AppKit.h>

// It must start when the bundle loads, before any test, which is why this is Objective-C. XCTest runs its tests on the main
// thread and waits in the run loop for some, so a loop that never ends would hang it: this is for Swift Testing's process alone.
__attribute__((constructor)) static void OuroTestLoop(void) {
    if (![NSProcessInfo.processInfo.processName isEqualToString:@"swiftpm-testing-helper"]) return;
    // From a timer, and not from a block on the main queue: that queue runs nothing else until its block ends.
    NSTimer *timer = [NSTimer timerWithTimeInterval:0 repeats:NO block:^(NSTimer *timer) {
        while (true) {
            @autoreleasepool {
                NSEvent *event = [NSApplication.sharedApplication nextEventMatchingMask:NSEventMaskAny untilDate:[NSDate dateWithTimeIntervalSinceNow:0.05] inMode:NSDefaultRunLoopMode dequeue:YES];
                if (event != nil) [NSApp sendEvent:event];
            }
        }
    }];
    [NSRunLoop.mainRunLoop addTimer:timer forMode:NSRunLoopCommonModes];
}
#endif
