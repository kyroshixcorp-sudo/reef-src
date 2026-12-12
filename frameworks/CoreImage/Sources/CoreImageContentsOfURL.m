// SPDX-FileCopyrightText: 2026 Alexandru Balan
// SPDX-License-Identifier: BSD-2-Clause
//
// CIImage from a file (macOS 10.4): the first image ImageIO reads from the URL, nil when it reads none. Photo Booth
// loads the textures of its effects this way (Resources/static.png, thermalMap.png, xrayMap.png ...).

#import <CoreImage/CoreImage.h>
#import <ImageIO/ImageIO.h>

@implementation CIImage (ReefContentsOfURL)
+ (CIImage *)imageWithContentsOfURL:(NSURL *)url
{
    return [[self alloc] initWithContentsOfURL:url options:nil];
}
+ (CIImage *)imageWithContentsOfURL:(NSURL *)url options:(NSDictionary *)options
{
    return [[self alloc] initWithContentsOfURL:url options:options];
}
- (instancetype)initWithContentsOfURL:(NSURL *)url
{
    return [self initWithContentsOfURL:url options:nil];
}
- (instancetype)initWithContentsOfURL:(NSURL *)url options:(NSDictionary *)options
{
    if (!url) return nil;
    CGImageSourceRef source = CGImageSourceCreateWithURL((__bridge CFURLRef)url, NULL);
    if (!source) return nil;
    CGImageRef image = CGImageSourceCreateImageAtIndex(source, 0, NULL);
    CFRelease(source);
    if (!image) return nil;
    self = [self initWithCGImage:image];
    CGImageRelease(image);
    return self;
}
@end
