// SPDX-FileCopyrightText: 2026 Alexandru Balan
// SPDX-License-Identifier: BSD-2-Clause
//
// -[NSBitmapImageRep _getCGImageRefCreateIfNecessary] (private; macOS 26 in the Mac VM: returns the same CGImage as
// -CGImage). Photo Booth checks that the bitmap answers it before adding the bitmap's CGImage to the JPEG it saves;
// without it no image was added and saving every photo failed.

#import <AppKit/AppKit.h>

@implementation NSBitmapImageRep (ReefCGImageCreateIfNecessary)
- (CGImageRef)_getCGImageRefCreateIfNecessary
{
    return self.CGImage;
}
@end
