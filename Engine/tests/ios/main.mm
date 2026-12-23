// The engine smoke test as an iOS app: UIKit runs the main thread as in the real app, the engine runs on its own
// (EngineThread), and the test, which blocks while it waits for the game, on a queue of its own. A timer on the main
// run loop counts its ticks meanwhile, which only a main thread the engine leaves alone can.
//
// Arguments after the app's: <host> <port> <tls-port> <sound-port>; the engine keeps its files in the app's Library. All
// the app and the engine write goes to EngineSmoke.log there, for run_engine_smoke.py: `xcrun simctl launch --console`
// may end with the app before it has read the last of its standard output. The app exits with the test's status.

#include "EngineSmoke.h"

#import <Foundation/Foundation.h>
#import <UIKit/UIKit.h>

#include <atomic>
#include <cstdio>
#include <string>
#include <unistd.h>

namespace {

std::atomic<int> gMainTicks{0};

void say(const std::string& line)
{
    std::printf("%s\n", line.c_str());
    std::fflush(stdout);
}

} // namespace

@interface SmokeAppDelegate : UIResponder <UIApplicationDelegate>
@property(nonatomic, strong) NSTimer* ticker;
@end

@implementation SmokeAppDelegate

- (BOOL)application:(UIApplication*)application didFinishLaunchingWithOptions:(NSDictionary*)launchOptions
{
    NSArray<NSString*>* args = NSProcessInfo.processInfo.arguments;
    if (args.count < 5) {
        say("usage: EngineSmoke <host> <port> <tls-port> <sound-port>");
        exit(2);
    }
    const std::string host = args[1].UTF8String;
    const int port = args[2].intValue;
    const int tlsPort = args[3].intValue;
    const int soundPort = args[4].intValue;
    NSString* library = NSSearchPathForDirectoriesInDomains(NSLibraryDirectory, NSUserDomainMask, YES).firstObject;
    const std::string configDir = [library stringByAppendingPathComponent:@"EngineSmoke"].UTF8String;

    self.ticker = [NSTimer scheduledTimerWithTimeInterval:0.1 repeats:YES block:^(NSTimer*) {
        gMainTicks++;
    }];
    dispatch_async(dispatch_get_global_queue(QOS_CLASS_USER_INITIATED, 0), ^{
        say(std::string("main thread is ") + ([NSThread isMainThread] ? "this one" : "UIKit's"));
        const auto started = gMainTicks.load();
        int status = runEngineSmoke(host, port, tlsPort, soundPort, configDir, say);
        const auto ticks = gMainTicks.load() - started;
        // The run takes seconds, so a main run loop that kept turning ticked many times
        if (ticks < 10) {
            say("FAILED: UIKit's main run loop ticked " + std::to_string(ticks) + " times while the engine ran");
            status = 1;
        } else {
            say("ok: UIKit's main run loop ticked " + std::to_string(ticks) + " times while the engine ran");
        }
        dispatch_async(dispatch_get_main_queue(), ^{
            say(status ? "EngineSmoke: FAILED" : "EngineSmoke: passed");
            exit(status);
        });
    });
    return YES;
}

@end

int main(int argc, char* argv[])
{
    @autoreleasepool {
        NSString* log = [NSHomeDirectory() stringByAppendingPathComponent:@"Library/EngineSmoke.log"];
        // Open until the app exits, as simctl may take the end of its console for the app's
        if (dup(STDOUT_FILENO) < 0 || !std::freopen(log.UTF8String, "w", stdout)
            || dup2(fileno(stdout), STDERR_FILENO) < 0) {
            std::perror("EngineSmoke.log");
            return 2;
        }
        // A file's is written only as it fills, which a crash would lose
        std::setvbuf(stdout, nullptr, _IOLBF, 0);
        return UIApplicationMain(argc, argv, nil, NSStringFromClass([SmokeAppDelegate class]));
    }
}
