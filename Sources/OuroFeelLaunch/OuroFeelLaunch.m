// Linked with OuroFeel, this makes every XCUIApplication.launch() in the UI test bundle ask for OS_ACTIVITY_DT_MODE off,
// with nothing for the app to add. XCTest turns it on, and it copies each line an app logs to the app's error output:
// XCTest's own reading of the screen logs about 75 MB in one Poopalz Duo check. When the Mac is too busy to empty that
// output, the app's main thread waits to write, and a check of the screen times out with nothing wrong in the app (#559).
// `print`, crash messages and the system's own log still arrive. A test that sets the variable itself keeps its value.
#import <Foundation/Foundation.h>
#import <objc/runtime.h>

// Swift has no code that runs when a bundle loads, which is why this is Objective-C. XCTest is loaded before the bundle
// that links it, so the class is there; without it (OuroFeelCore's tests on a Mac) this does nothing.
__attribute__((constructor)) static void OuroFeelQuietLaunches(void) {
    SEL launch = sel_registerName("launch");
    Method method = class_getInstanceMethod(objc_getClass("XCUIApplication"), launch);
    if (method == NULL) return;
    void (*original)(id, SEL) = (void (*)(id, SEL))method_getImplementation(method);
    method_setImplementation(method, imp_implementationWithBlock(^(id app) {
        NSMutableDictionary *environment = [NSMutableDictionary dictionaryWithDictionary:[app valueForKey:@"launchEnvironment"]];
        if (environment[@"OS_ACTIVITY_DT_MODE"] == nil) {
            environment[@"OS_ACTIVITY_DT_MODE"] = @"NO";
        }
        // Ouro HX's fields then say what they paint, past their accessible frames, for "content keeps clear of the
        // chrome" to judge against the keyboard (#765).
        if (environment[@"OURO_FEEL_PAINTED"] == nil) environment[@"OURO_FEEL_PAINTED"] = @"1";
        [app setValue:environment forKey:@"launchEnvironment"];
        original(app, launch);
    }));
}
