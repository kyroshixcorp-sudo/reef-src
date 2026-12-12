// SPDX-FileCopyrightText: 2026 Alexandru Balan
// SPDX-License-Identifier: BSD-2-Clause
//
// CICrop and CIAffineTransform (built-in filters since macOS 10.4): Reef's CIFilter answered its input image unchanged
// for both. As on macOS, CICrop's output is the input cropped to inputRectangle (x, y, width, height) and
// CIAffineTransform's is the input with inputTransform (an NSValue of an NSAffineTransformStruct or an
// NSAffineTransform) applied. Photo Booth crops every camera frame and every effect's output with CICrop.

#import <AppKit/AppKit.h>
#import <CoreImage/CoreImage.h>
#import <objc/runtime.h>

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
    return [_reefName isEqualToString:@"CICrop"] ? @[ @"inputImage", @"inputRectangle" ] : @[ @"inputImage", @"inputTransform" ];
}
- (NSArray<NSString *> *)outputKeys { return @[ @"outputImage" ]; }
- (void)setDefaults {}
- (CIImage *)outputImage
{
    CIImage *input = _reefValues[kCIInputImageKey];
    if (!input) return nil;
    if ([_reefName isEqualToString:@"CICrop"]) {
        CIVector *r = _reefValues[@"inputRectangle"];
        if (!r) return input;
        return [input imageByCroppingToRect:CGRectMake(r.X, r.Y, r.Z, r.W)];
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
    return [name isEqualToString:@"CICrop"] || [name isEqualToString:@"CIAffineTransform"];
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
