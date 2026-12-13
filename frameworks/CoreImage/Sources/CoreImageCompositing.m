// SPDX-FileCopyrightText: 2026 Alexandru Balan
// SPDX-License-Identifier: BSD-2-Clause
//
// -[CIImage imageByCompositingOverImage:] (macOS 10.4 API): the receiver composited over the destination with the
// source-over operator, i.e. CISourceOverCompositing with the receiver as inputImage and the destination as
// inputBackgroundImage (Apple's Core Image Programming Guide describes it as that filter). Reef's CIImage did not
// have it, so Photo Booth's Lovestruck hearts (sprites composited over the frame) gave a nil image.

#import <CoreImage/CoreImage.h>
#import <objc/runtime.h>

static CIImage *ReefCompositeOver(CIImage *self, SEL _cmd, CIImage *destination)
{
    if (!destination) return self;
    CIFilter *filter = [CIFilter filterWithName:@"CISourceOverCompositing"];
    [filter setValue:self forKey:kCIInputImageKey];
    [filter setValue:destination forKey:kCIInputBackgroundImageKey];
    return filter.outputImage ?: self;
}

__attribute__((constructor)) static void ReefAddCompositeOver(void)
{
    class_addMethod([CIImage class], @selector(imageByCompositingOverImage:), (IMP)ReefCompositeOver, "@@:@");
}
