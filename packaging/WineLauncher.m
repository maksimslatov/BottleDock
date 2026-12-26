#import <Foundation/Foundation.h>
#include <sys/stat.h>
#include <unistd.h>

// The runner derives both engine/bottles and logs from its own resolved path.
static BOOL prepareRunner(NSString *resources, NSString *root) {
    NSFileManager *files = NSFileManager.defaultManager;
    NSString *engine = [root stringByAppendingPathComponent:@"engine"];
    NSString *source = [resources stringByAppendingPathComponent:@"engine/runner"];
    NSString *target = [engine stringByAppendingPathComponent:@"runner"];
    NSError *error = nil;
    if (![files createDirectoryAtPath:engine withIntermediateDirectories:YES
                           attributes:@{NSFilePosixPermissions: @0700} error:&error]) {
        NSLog(@"WineLauncher: %@", error);
        return NO;
    }
    if (![files isWritableFileAtPath:root] || ![files isWritableFileAtPath:engine]) {
        NSLog(@"WineLauncher: yazma izni yok: %@", root);
        return NO;
    }
    // Older packages installed the same file with mode 0600.
    NSDictionary *attributes = [files attributesOfItemAtPath:target error:nil];
    if (![attributes.fileType isEqualToString:NSFileTypeRegular] ||
        attributes.filePosixPermissions != 0700 || ![files contentsEqualAtPath:source andPath:target]) {
        NSData *data = [NSData dataWithContentsOfFile:source options:0 error:&error];
        if (!data || ![data writeToFile:target options:NSDataWritingAtomic error:&error]) {
            NSLog(@"WineLauncher: %@", error);
            return NO;
        }
        if (chmod(target.fileSystemRepresentation, 0700)) {
            perror("WineLauncher: chmod runner");
            return NO;
        }
    }
    return YES;
}

int main(int argc, char **argv) {
    @autoreleasepool {
        NSBundle *app = NSBundle.mainBundle;
        NSString *bin = app.executablePath.stringByDeletingLastPathComponent;
        NSString *gui = [bin stringByAppendingPathComponent:@"WineLauncherGUI"];
        NSDictionary *env = NSProcessInfo.processInfo.environment;
        NSString *path = env[@"PATH"] ?: @"/usr/bin:/bin:/usr/sbin:/sbin";
        if (![env[@"WINE_LAUNCHER_ROOT"] length]) {
            NSString *home = env[@"HOME"] ?: NSHomeDirectory();
            NSString *root = [home stringByAppendingPathComponent:@"Library/Application Support/WineLauncher"];
            if (!home.isAbsolutePath || !prepareRunner(app.resourcePath, root)) return 1;
            if (setenv("WINE_LAUNCHER_ROOT", root.fileSystemRepresentation, 1)) {
                perror("WINE_LAUNCHER_ROOT");
                return 1;
            }
            // Resolve the unchanged #!/usr/bin/env python3 to the bundled interpreter.
            NSString *helpers = [app.bundlePath stringByAppendingPathComponent:@"Contents/Helpers"];
            path = [NSString stringWithFormat:@"%@:%@", helpers, path];
        }
        path = [path stringByAppendingString:@":/opt/homebrew/bin:/usr/local/bin:/Applications/Wine Stable.app/Contents/Resources/wine/bin"];
        if (setenv("PATH", path.fileSystemRepresentation, 1)) {
            perror("PATH");
            return 1;
        }
        argv[0] = (char *)gui.fileSystemRepresentation;
        execv(argv[0], argv);
        perror("WineLauncherGUI");
        return 1;
    }
}
