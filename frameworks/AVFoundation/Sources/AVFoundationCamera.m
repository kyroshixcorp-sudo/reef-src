// SPDX-FileCopyrightText: 2026 Alexandru Balan
// SPDX-License-Identifier: BSD-2-Clause
//
// The camera the system prefers (macOS 13): the user's preferred camera when it is connected, else the default video
// device (Reef's AVCaptureDevice lists the host's V4L2 cameras). Photo Booth starts its preview with it.

#import <AVFoundation/AVFoundation.h>
#import <objc/runtime.h>

static char kUserPreferred;

@implementation AVCaptureDevice (ReefPreferredCamera)
+ (AVCaptureDevice *)userPreferredCamera
{
    AVCaptureDevice *device = objc_getAssociatedObject(self, &kUserPreferred);
    return device.connected ? device : nil;
}
+ (BOOL)automaticallyNotifiesObserversOfUserPreferredCamera
{
    return NO;
}
+ (void)setUserPreferredCamera:(AVCaptureDevice *)device
{
    [self willChangeValueForKey:@"userPreferredCamera"];
    [self willChangeValueForKey:@"systemPreferredCamera"];
    objc_setAssociatedObject(self, &kUserPreferred, device, OBJC_ASSOCIATION_RETAIN);
    [self didChangeValueForKey:@"systemPreferredCamera"];
    [self didChangeValueForKey:@"userPreferredCamera"];
}
+ (AVCaptureDevice *)systemPreferredCamera
{
    AVCaptureDevice *device = [self userPreferredCamera] ?: [self defaultDeviceWithMediaType:AVMediaTypeVideo];
    // The system publishes its preferred camera once its device discovery has run, so a key-value observer of
    // systemPreferredCamera (Photo Booth's CameraController) hears of the camera once after asking for it at launch:
    // that is what makes Photo Booth update its camera status and show the preview.
    static dispatch_once_t published;
    if (device)
        dispatch_once(&published, ^{
            dispatch_async(dispatch_get_main_queue(), ^{
                [AVCaptureDevice willChangeValueForKey:@"systemPreferredCamera"];
                [AVCaptureDevice didChangeValueForKey:@"systemPreferredCamera"];
            });
        });
    if (getenv("REEF_AV_LOG"))
        fprintf(stderr, "[av] systemPreferredCamera: %s (%s)\n", device.localizedName.UTF8String ?: "none",
                [[[self devicesWithMediaType:AVMediaTypeVideo] valueForKey:@"localizedName"] description].UTF8String);
    return device;
}
@end
