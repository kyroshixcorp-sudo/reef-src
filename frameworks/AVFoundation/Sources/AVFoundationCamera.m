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
+ (void)setUserPreferredCamera:(AVCaptureDevice *)device
{
    objc_setAssociatedObject(self, &kUserPreferred, device, OBJC_ASSOCIATION_RETAIN);
}
+ (AVCaptureDevice *)systemPreferredCamera
{
    AVCaptureDevice *device = [self userPreferredCamera] ?: [self defaultDeviceWithMediaType:AVMediaTypeVideo];
    if (getenv("REEF_AV_LOG"))
        fprintf(stderr, "[av] systemPreferredCamera: %s (%s)\n", device.localizedName.UTF8String ?: "none",
                [[[self devicesWithMediaType:AVMediaTypeVideo] valueForKey:@"localizedName"] description].UTF8String);
    return device;
}
@end
