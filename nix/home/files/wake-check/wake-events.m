// Send a line on each system wake. The shell handles sampling and retention.
#import <AppKit/AppKit.h>
#include <stdio.h>

int main(void) {
    @autoreleasepool {
        NSNotificationCenter *center = NSWorkspace.sharedWorkspace.notificationCenter;
        [center addObserverForName:NSWorkspaceDidWakeNotification
                            object:nil
                             queue:nil
                        usingBlock:^(NSNotification *note) {
                            puts("wake");
                            fflush(stdout);
                        }];
        [[NSRunLoop currentRunLoop] run];
    }
    return 1;
}
