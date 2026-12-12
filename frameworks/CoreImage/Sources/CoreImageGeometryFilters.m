// SPDX-FileCopyrightText: 2026 Alexandru Balan
// SPDX-License-Identifier: BSD-2-Clause
//
// CICrop, CIAffineTransform, CIConstantColorGenerator and CIColorMap (built-in filters since macOS 10.4): Reef's CIFilter answered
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
    if ([_reefName isEqualToString:@"CIColorMap"]) return [self reefColorMap:input];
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
// CIColorMap: each pixel takes the colour of the gradient image's first row at the pixel's luminance (Rec. 709
// weights 0.2125, 0.7154, 0.0721 across the gradient's width; measured on macOS 26: red -> 54/255, green -> 182/255,
// blue -> 18/255, grey 0.5 -> 128/255 of a 256-pixel ramp). Alpha is kept.
- (CIImage *)reefColorMap:(CIImage *)input
{
    CIImage *gradient = _reefValues[@"inputGradientImage"];
    CGRect rect = CGRectIntegral(input.extent);
    if (!gradient || CGRectIsEmpty(rect) || CGRectIsInfinite(rect)) return input;
    CGRect grect = CGRectIntegral(gradient.extent);
    size_t w = (size_t)rect.size.width, h = (size_t)rect.size.height, gw = (size_t)grect.size.width;
    if (!gw) return input;
    CIContext *context = [CIContext contextWithOptions:nil];
    CGColorSpaceRef space = CGColorSpaceCreateDeviceRGB();
    uint8_t *ramp = malloc(gw * 4);
    [context render:gradient toBitmap:ramp rowBytes:gw * 4 bounds:CGRectMake(grect.origin.x, grect.origin.y, gw, 1)
             format:kCIFormatRGBA8 colorSpace:space];
    CFMutableDataRef data = CFDataCreateMutable(NULL, w * h * 4);
    CFDataSetLength(data, w * h * 4);
    uint8_t *px = CFDataGetMutableBytePtr(data);
    [context render:input toBitmap:px rowBytes:w * 4 bounds:rect format:kCIFormatRGBA8 colorSpace:space];
    for (size_t i = 0; i < w * h; i++) {
        uint8_t *p = px + i * 4;
        double lum = (0.2125 * p[0] + 0.7154 * p[1] + 0.0721 * p[2]) / 255.0;
        size_t x = (size_t)lrint(lum * (gw - 1));
        if (x >= gw) x = gw - 1;
        const uint8_t *g = ramp + x * 4;
        p[0] = (uint8_t)(g[0] * p[3] / 255);
        p[1] = (uint8_t)(g[1] * p[3] / 255);
        p[2] = (uint8_t)(g[2] * p[3] / 255);
    }
    free(ramp);
    CGDataProviderRef provider = CGDataProviderCreateWithCFData(data);
    CFRelease(data);
    CGImageRef cg = CGImageCreate(w, h, 8, 32, w * 4, space, kCGImageAlphaPremultipliedLast, provider, NULL, false,
                                  kCGRenderingIntentDefault);
    CGDataProviderRelease(provider);
    CGColorSpaceRelease(space);
    CIImage *mapped = [[CIImage imageWithCGImage:cg] imageByApplyingTransform:CGAffineTransformMakeTranslation(rect.origin.x, rect.origin.y)];
    CGImageRelease(cg);
    return mapped;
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
           [name isEqualToString:@"CIConstantColorGenerator"] || [name isEqualToString:@"CIColorMap"];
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
