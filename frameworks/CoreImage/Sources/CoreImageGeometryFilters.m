// SPDX-FileCopyrightText: 2026 Alexandru Balan
// SPDX-License-Identifier: BSD-2-Clause
//
// CICrop, CIAffineTransform and CIConstantColorGenerator (built-in filters since macOS 10.4): Reef's CIFilter answered
// its input image unchanged (or nil without one). As on macOS, CICrop's output is the input cropped to inputRectangle
// (x, y, width, height), CIAffineTransform's is the input with inputTransform (an NSValue of an
// NSAffineTransformStruct or an NSAffineTransform) applied, and CIConstantColorGenerator's is inputColor everywhere.
// Reef's CIImage holds a CGImage and -imageByCroppingToRect: keeps the whole image, so a crop that cuts the image is
// rendered, and the "infinite" colour image is a one-pixel image scaled over a large square.
// Photo Booth crops every camera frame and every effect's output with CICrop and fills with colour generators.

#import <AppKit/AppKit.h>
#import <CoreImage/CoreImage.h>
#import <objc/runtime.h>
#include <math.h>

@interface ReefGeometryFilter : CIFilter
@property (nonatomic, copy) NSString *reefName;
@property (nonatomic, strong) NSMutableDictionary *reefValues;
@end

@implementation ReefGeometryFilter
- (void)setValue:(id)value forKey:(NSString *)key
{
    if (!_reefValues) _reefValues = [NSMutableDictionary dictionary];
    if (value) _reefValues[key] = value;
    else [_reefValues removeObjectForKey:key];
}
- (id)valueForKey:(NSString *)key
{
    if ([key isEqualToString:@"outputImage"]) return self.outputImage;
    return _reefValues[key];
}
- (NSString *)name { return _reefName; }
- (NSArray<NSString *> *)inputKeys
{
    if ([_reefName isEqualToString:@"CIConstantColorGenerator"]) return @[ @"inputColor" ];
    return [_reefName isEqualToString:@"CICrop"] ? @[ @"inputImage", @"inputRectangle" ] : @[ @"inputImage", @"inputTransform" ];
}
- (NSArray<NSString *> *)outputKeys { return @[ @"outputImage" ]; }
- (void)setDefaults {}
- (CIImage *)outputImage
{
    if ([_reefName isEqualToString:@"CIConstantColorGenerator"]) {
        CIColor *color = _reefValues[kCIInputColorKey] ?: [CIColor blackColor];
        uint8_t px[4] = { (uint8_t)lrint(color.red * color.alpha * 255), (uint8_t)lrint(color.green * color.alpha * 255),
                          (uint8_t)lrint(color.blue * color.alpha * 255), (uint8_t)lrint(color.alpha * 255) };
        CFDataRef data = CFDataCreate(NULL, px, 4);
        CGDataProviderRef provider = CGDataProviderCreateWithCFData(data);
        CFRelease(data);
        CGColorSpaceRef space = CGColorSpaceCreateDeviceRGB();
        CGImageRef cg = CGImageCreate(1, 1, 8, 32, 4, space, kCGImageAlphaPremultipliedLast, provider, NULL, false,
                                      kCGRenderingIntentDefault);
        CGDataProviderRelease(provider);
        CGColorSpaceRelease(space);
        const CGFloat side = 32768;
        CGAffineTransform t = CGAffineTransformMake(side, 0, 0, side, -side / 2, -side / 2);
        CIImage *image = [[CIImage imageWithCGImage:cg] imageByApplyingTransform:t];
        CGImageRelease(cg);
        return image;
    }
    CIImage *input = _reefValues[kCIInputImageKey];
    if (!input) return nil;
    if ([_reefName isEqualToString:@"CICrop"]) {
        CIVector *r = _reefValues[@"inputRectangle"];
        if (!r) return input;
        CGRect rect = CGRectIntegral(CGRectIntersection(CGRectMake(r.X, r.Y, r.Z, r.W), input.extent));
        if (CGRectIsEmpty(rect)) return [CIImage emptyImage];
        if (CGRectContainsRect(rect, CGRectIntegral(input.extent))) return input;
        size_t w = (size_t)rect.size.width, h = (size_t)rect.size.height;
        CFMutableDataRef data = CFDataCreateMutable(NULL, w * h * 4);
        CFDataSetLength(data, w * h * 4);
        CGColorSpaceRef space = CGColorSpaceCreateDeviceRGB();
        [[CIContext contextWithOptions:nil] render:input toBitmap:CFDataGetMutableBytePtr(data) rowBytes:w * 4 bounds:rect
                                            format:kCIFormatRGBA8 colorSpace:space];
        CGDataProviderRef provider = CGDataProviderCreateWithCFData(data);
        CFRelease(data);
        CGImageRef cg = CGImageCreate(w, h, 8, 32, w * 4, space, kCGImageAlphaPremultipliedLast, provider, NULL, false,
                                      kCGRenderingIntentDefault);
        CGDataProviderRelease(provider);
        CGColorSpaceRelease(space);
        CIImage *cropped = [[CIImage imageWithCGImage:cg] imageByApplyingTransform:CGAffineTransformMakeTranslation(rect.origin.x, rect.origin.y)];
        CGImageRelease(cg);
        return cropped;
    }
    id t = _reefValues[kCIInputTransformKey];
    CGAffineTransform m = CGAffineTransformIdentity;
    if ([t isKindOfClass:[NSAffineTransform class]]) {
        NSAffineTransformStruct s = [(NSAffineTransform *)t transformStruct];
        m = CGAffineTransformMake(s.m11, s.m12, s.m21, s.m22, s.tX, s.tY);
    } else if ([t isKindOfClass:[NSValue class]]) {
        NSAffineTransformStruct s;
        [(NSValue *)t getValue:&s size:sizeof s];
        m = CGAffineTransformMake(s.m11, s.m12, s.m21, s.m22, s.tX, s.tY);
    }
    return [input imageByApplyingTransform:m];
}
- (id)copyWithZone:(NSZone *)zone
{
    ReefGeometryFilter *copy = [ReefGeometryFilter new];
    copy.reefName = _reefName;
    copy.reefValues = [_reefValues mutableCopy];
    return copy;
}
@end

static BOOL ReefIsGeometryFilter(NSString *name)
{
    return [name isEqualToString:@"CICrop"] || [name isEqualToString:@"CIAffineTransform"] ||
           [name isEqualToString:@"CIConstantColorGenerator"];
}

static ReefGeometryFilter *ReefMakeGeometryFilter(NSString *name, NSDictionary *params)
{
    ReefGeometryFilter *filter = [ReefGeometryFilter new];
    filter.reefName = name;
    for (NSString *key in params) [filter setValue:params[key] forKey:key];
    return filter;
}

__attribute__((constructor)) static void ReefGeometryFiltersInstall(void)
{
    Class meta = object_getClass([CIFilter class]);
    {
        SEL sel = @selector(filterWithName:);
        Method m = class_getInstanceMethod(meta, sel);
        CIFilter *(*original)(id, SEL, NSString *) = (void *)method_getImplementation(m);
        method_setImplementation(m, imp_implementationWithBlock(^CIFilter *(id cls, NSString *name) {
            if (ReefIsGeometryFilter(name)) return ReefMakeGeometryFilter(name, nil);
            return original(cls, sel, name);
        }));
    }
    {
        SEL sel = @selector(filterWithName:withInputParameters:);
        Method m = class_getInstanceMethod(meta, sel);
        CIFilter *(*original)(id, SEL, NSString *, NSDictionary *) = (void *)method_getImplementation(m);
        method_setImplementation(m, imp_implementationWithBlock(^CIFilter *(id cls, NSString *name, NSDictionary *params) {
            if (ReefIsGeometryFilter(name)) return ReefMakeGeometryFilter(name, params);
            return original(cls, sel, name, params);
        }));
    }
}
