// SPDX-FileCopyrightText: 2026 Alexandru Balan
// SPDX-License-Identifier: BSD-2-Clause
//
// Built-in Core Image filters that Reef's CIFilter answered with its input unchanged, rendered on the CPU: blurs and
// glows (CIGaussianBlur, CIBloom, CIGloom), colour (CIColorPosterize, CIVignette, CIDotScreen), compositing
// (CISourceOverCompositing, CIMultiplyCompositing, CIOverlayBlendMode, CIBlendWithMask) and distortions (CITwirlDistortion, CIBumpDistortion, CIPinchDistortion, CICircleSplashDistortion,
// CIKaleidoscope). Photo Booth builds its Glow, Comic Book, Thermal Camera, X-Ray and page 3 distortion effects from
// these (the filter names are in its binary). Parameters, defaults and formulas follow Apple's Core Image Filter
// Reference; images are 8-bit premultiplied RGBA, so results are close to, not bit-identical with, macOS.
// CITemperatureAndTint and CIColorDodgeBlendMode are implemented but not enabled: with the values Photo Booth passes
// they turned Black and White black and Color Pencil white (formulas not matched to the Mac VM yet).

#import <AppKit/AppKit.h>
#import <CoreImage/CoreImage.h>
#import <objc/runtime.h>
#include <math.h>
#include <stdlib.h>
#include <string.h>

static NSArray<NSString *> *ReefPixelFilterNames(void)
{
    static NSArray *names;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        names = @[ @"CIGaussianBlur", @"CIBloom", @"CIGloom", @"CIColorPosterize",
                   @"CIVignette", @"CIDotScreen", @"CISourceOverCompositing", @"CIMultiplyCompositing",
                   @"CIOverlayBlendMode", @"CIBlendWithMask", @"CITwirlDistortion",
                   @"CIBumpDistortion", @"CIPinchDistortion", @"CICircleSplashDistortion", @"CIKaleidoscope" ];
    });
    return names;
}

// A bitmap of an image over a rectangle: float RGBA, premultiplied, row 0 at the top of the rectangle.
typedef struct {
    size_t w, h;
    CGRect rect;
    float *p;
} ReefBitmap;

static const CGFloat kReefHuge = 16384;

static BOOL ReefIsHuge(CGRect r) { return CGRectIsInfinite(r) || r.size.width > kReefHuge || r.size.height > kReefHuge; }

static ReefBitmap ReefRender(CIImage *image, CGRect rect)
{
    ReefBitmap b = { (size_t)rect.size.width, (size_t)rect.size.height, rect, NULL };
    size_t n = b.w * b.h * 4;
    uint8_t *px = calloc(n, 1);
    b.p = malloc(n * sizeof(float));
    if (image) {
        CGColorSpaceRef space = CGColorSpaceCreateDeviceRGB();
        [[CIContext contextWithOptions:nil] render:image toBitmap:px rowBytes:b.w * 4 bounds:rect format:kCIFormatRGBA8
                                        colorSpace:space];
        CGColorSpaceRelease(space);
    }
    for (size_t i = 0; i < n; i++) b.p[i] = px[i] / 255.f;
    free(px);
    return b;
}

static CIImage *ReefImageFromBitmap(ReefBitmap b)
{
    size_t n = b.w * b.h * 4;
    CFMutableDataRef data = CFDataCreateMutable(NULL, n);
    CFDataSetLength(data, n);
    uint8_t *px = CFDataGetMutableBytePtr(data);
    for (size_t i = 0; i < n; i += 4) {
        float a = fminf(fmaxf(b.p[i + 3], 0), 1);
        for (int c = 0; c < 3; c++) px[i + c] = (uint8_t)lrintf(fminf(fmaxf(b.p[i + c], 0), a) * 255);
        px[i + 3] = (uint8_t)lrintf(a * 255);
    }
    free(b.p);
    CGDataProviderRef provider = CGDataProviderCreateWithCFData(data);
    CFRelease(data);
    CGColorSpaceRef space = CGColorSpaceCreateDeviceRGB();
    CGImageRef cg = CGImageCreate(b.w, b.h, 8, 32, b.w * 4, space, kCGImageAlphaPremultipliedLast, provider, NULL, false,
                                  kCGRenderingIntentDefault);
    CGDataProviderRelease(provider);
    CGColorSpaceRelease(space);
    CIImage *out = [[CIImage imageWithCGImage:cg] imageByApplyingTransform:CGAffineTransformMakeTranslation(b.rect.origin.x, b.rect.origin.y)];
    CGImageRelease(cg);
    return out;
}

// Gaussian blur as three box blurs (standard deviation = radius, as Core Image's inputRadius), edges clamped.
static void ReefBoxPass(float *src, float *dst, size_t w, size_t h, int r, BOOL horizontal)
{
    size_t lines = horizontal ? h : w, len = horizontal ? w : h;
    size_t step = horizontal ? 4 : w * 4, lineStep = horizontal ? w * 4 : 4;
    float norm = 1.f / (2 * r + 1);
    for (size_t l = 0; l < lines; l++) {
        float *s = src + l * lineStep, *d = dst + l * lineStep;
        for (int c = 0; c < 4; c++) {
            float acc = 0;
            for (int k = -r; k <= r; k++) acc += s[(size_t)MIN(MAX(k, 0), (int)len - 1) * step + c];
            for (size_t i = 0; i < len; i++) {
                d[i * step + c] = acc * norm;
                int add = MIN((int)i + r + 1, (int)len - 1), sub = MAX((int)i - r, 0);
                acc += s[(size_t)add * step + c] - s[(size_t)sub * step + c];
            }
        }
    }
}

static float *ReefBlurred(const ReefBitmap *b, double sigma)
{
    size_t n = b->w * b->h * 4;
    float *a = malloc(n * sizeof(float)), *t = malloc(n * sizeof(float));
    memcpy(a, b->p, n * sizeof(float));
    if (sigma < 0.5) {
        free(t);
        return a;
    }
    int r = (int)lrint((sqrt(4 * sigma * sigma + 1) - 1) / 2);
    if (r < 1) r = 1;
    for (int pass = 0; pass < 3; pass++) {
        ReefBoxPass(a, t, b->w, b->h, r, YES);
        ReefBoxPass(t, a, b->w, b->h, r, NO);
    }
    free(t);
    return a;
}

static void ReefSample(const ReefBitmap *b, double x, double y, float *out)
{
    // x, y in image coordinates (origin bottom left); bilinear, clamped to the edge.
    double fx = x - b->rect.origin.x - 0.5, fy = (b->rect.origin.y + b->rect.size.height) - y - 0.5;
    fx = fmin(fmax(fx, 0), b->w - 1);
    fy = fmin(fmax(fy, 0), b->h - 1);
    size_t x0 = (size_t)fx, y0 = (size_t)fy, x1 = MIN(x0 + 1, b->w - 1), y1 = MIN(y0 + 1, b->h - 1);
    float ax = (float)(fx - x0), ay = (float)(fy - y0);
    for (int c = 0; c < 4; c++) {
        float p00 = b->p[(y0 * b->w + x0) * 4 + c], p10 = b->p[(y0 * b->w + x1) * 4 + c];
        float p01 = b->p[(y1 * b->w + x0) * 4 + c], p11 = b->p[(y1 * b->w + x1) * 4 + c];
        out[c] = (p00 * (1 - ax) + p10 * ax) * (1 - ay) + (p01 * (1 - ax) + p11 * ax) * ay;
    }
}

// Black body colour (linear-ish sRGB, normalised) for a temperature in kelvin; used by CITemperatureAndTint.
static void ReefKelvin(double k, double tint, double rgb[3])
{
    double t = fmin(fmax(k, 1000), 40000) / 100, r, g, b;
    r = t <= 66 ? 255 : 329.698727446 * pow(t - 60, -0.1332047592);
    g = t <= 66 ? 99.4708025861 * log(t) - 161.1195681661 : 288.1221695283 * pow(t - 60, -0.0755148492);
    b = t >= 66 ? 255 : (t <= 19 ? 0 : 138.5177312231 * log(t - 10) - 305.0447927307);
    rgb[0] = fmin(fmax(r, 1), 255) / 255;
    rgb[1] = fmin(fmax(g, 1), 255) / 255 * (1 - tint / 1000.0);
    rgb[2] = fmin(fmax(b, 1), 255) / 255;
}

@interface ReefPixelFilter : CIFilter
@property (nonatomic, copy) NSString *reefName;
@property (nonatomic, strong) NSMutableDictionary *reefValues;
@end

@implementation ReefPixelFilter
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
    NSMutableArray *keys = [NSMutableArray arrayWithObject:@"inputImage"];
    if ([_reefName hasSuffix:@"Compositing"] || [_reefName hasSuffix:@"BlendMode"] || [_reefName isEqualToString:@"CIBlendWithMask"])
        [keys addObject:@"inputBackgroundImage"];
    if ([_reefName isEqualToString:@"CIBlendWithMask"]) [keys addObject:@"inputMaskImage"];
    return keys;
}
- (NSArray<NSString *> *)outputKeys { return @[ @"outputImage" ]; }
- (void)setDefaults {}
- (double)number:(NSString *)key default:(double)value
{
    id v = _reefValues[key];
    return [v respondsToSelector:@selector(doubleValue)] ? [v doubleValue] : value;
}
- (CIVector *)vector:(NSString *)key default:(CIVector *)value
{
    id v = _reefValues[key];
    return [v isKindOfClass:[CIVector class]] ? v : value;
}
- (id)copyWithZone:(NSZone *)zone
{
    ReefPixelFilter *copy = [ReefPixelFilter new];
    copy.reefName = _reefName;
    copy.reefValues = [_reefValues mutableCopy];
    return copy;
}

- (CIImage *)outputImage
{
    CIImage *input = _reefValues[kCIInputImageKey];
    CIImage *background = _reefValues[kCIInputBackgroundImageKey];
    NSString *n = _reefName;
    BOOL blend = [n hasSuffix:@"Compositing"] || [n hasSuffix:@"BlendMode"] || [n isEqualToString:@"CIBlendWithMask"];
    if (!input) return blend ? background : nil;
    if (blend && !background) return input;
    CGRect rect = input.extent;
    if (blend) {
        CGRect a = input.extent, b = background.extent;
        rect = ReefIsHuge(a) ? b : ReefIsHuge(b) ? a : CGRectUnion(a, b);
    }
    rect = CGRectIntegral(rect);
    if (CGRectIsEmpty(rect) || ReefIsHuge(rect)) return input;
    ReefBitmap src = ReefRender(input, rect);
    size_t count = src.w * src.h;
    float *p = src.p;

    if (blend) {
        ReefBitmap bg = ReefRender(background, rect);
        ReefBitmap mask = { 0 };
        if ([n isEqualToString:@"CIBlendWithMask"]) mask = ReefRender(_reefValues[@"inputMaskImage"], rect);
        for (size_t i = 0; i < count; i++) {
            float *s = p + i * 4, *d = bg.p + i * 4, sa = s[3], da = d[3];
            float o[4];
            if ([n isEqualToString:@"CISourceOverCompositing"]) {
                for (int c = 0; c < 4; c++) o[c] = s[c] + d[c] * (1 - sa);
            } else if ([n isEqualToString:@"CIMultiplyCompositing"]) {
                for (int c = 0; c < 3; c++) o[c] = s[c] * d[c] + s[c] * (1 - da) + d[c] * (1 - sa);
                o[3] = sa + da - sa * da;
            } else if ([n isEqualToString:@"CIBlendWithMask"]) {
                float *m = mask.p + i * 4;
                float k = 0.2125f * m[0] + 0.7154f * m[1] + 0.0721f * m[2];
                for (int c = 0; c < 4; c++) o[c] = s[c] * k + d[c] * (1 - k);
            } else {
                // Separable blend modes (PDF / W3C formulas) on unpremultiplied colours.
                BOOL overlay = [n isEqualToString:@"CIOverlayBlendMode"];
                for (int c = 0; c < 3; c++) {
                    float cs = sa > 0 ? s[c] / sa : 0, cb = da > 0 ? d[c] / da : 0, r;
                    if (overlay) r = cb <= 0.5f ? 2 * cs * cb : 1 - 2 * (1 - cs) * (1 - cb);
                    else r = cb == 0 ? 0 : cs >= 1 ? 1 : fminf(1, cb / (1 - cs));
                    o[c] = sa * da * r + s[c] * (1 - da) + d[c] * (1 - sa);
                }
                o[3] = sa + da - sa * da;
            }
            memcpy(s, o, sizeof o);
        }
        free(bg.p);
        free(mask.p);
        return ReefImageFromBitmap(src);
    }

    if ([n isEqualToString:@"CIGaussianBlur"] || [n isEqualToString:@"CIBloom"] || [n isEqualToString:@"CIGloom"]) {
        float *blur = ReefBlurred(&src, [self number:@"inputRadius" default:10]);
        double intensity = [self number:@"inputIntensity" default:[n isEqualToString:@"CIGaussianBlur"] ? 1 : 0.5];
        for (size_t i = 0; i < count * 4; i++) {
            if ([n isEqualToString:@"CIGaussianBlur"]) p[i] = blur[i];
            else if ((i & 3) == 3) continue;
            else if ([n isEqualToString:@"CIBloom"]) p[i] = p[i] + (float)intensity * blur[i] * (1 - p[i]) * 2;
            else p[i] = p[i] * (1 - (float)intensity) + (float)intensity * p[i] * blur[i] * 1.2f;
        }
        free(blur);
        return ReefImageFromBitmap(src);
    }
    if ([n isEqualToString:@"CIColorPosterize"]) {
        double levels = fmax([self number:@"inputLevels" default:6], 1);
        for (size_t i = 0; i < count; i++) {
            float a = p[i * 4 + 3];
            if (a <= 0) continue;
            for (int c = 0; c < 3; c++) p[i * 4 + c] = (float)(floor(p[i * 4 + c] / a * levels) / levels) * a;
        }
        return ReefImageFromBitmap(src);
    }
    if ([n isEqualToString:@"CITemperatureAndTint"]) {
        CIVector *neutral = [self vector:@"inputNeutral" default:[CIVector vectorWithX:6500 Y:0]];
        CIVector *target = [self vector:@"inputTargetNeutral" default:[CIVector vectorWithX:6500 Y:0]];
        double from[3], to[3];
        ReefKelvin(neutral.X, neutral.Y, from);
        ReefKelvin(target.X, target.Y, to);
        float gain[3];
        for (int c = 0; c < 3; c++) gain[c] = (float)(from[c] / to[c]);
        float m = fmaxf(gain[0], fmaxf(gain[1], gain[2]));
        for (int c = 0; c < 3; c++) gain[c] /= m;
        for (size_t i = 0; i < count; i++)
            for (int c = 0; c < 3; c++) p[i * 4 + c] *= gain[c];
        return ReefImageFromBitmap(src);
    }
    if ([n isEqualToString:@"CIVignette"]) {
        double radius = [self number:@"inputRadius" default:1], intensity = [self number:@"inputIntensity" default:0];
        double cx = src.w / 2.0, cy = src.h / 2.0, half = hypot(cx, cy);
        for (size_t y = 0; y < src.h; y++)
            for (size_t x = 0; x < src.w; x++) {
                double d = hypot(x + 0.5 - cx, y + 0.5 - cy) / half;
                double v = 1 - 0.5 * intensity * pow(fmin(d * radius, 1), 2);
                for (int c = 0; c < 3; c++) p[(y * src.w + x) * 4 + c] *= (float)fmax(v, 0);
            }
        return ReefImageFromBitmap(src);
    }
    if ([n isEqualToString:@"CIDotScreen"]) {
        CIVector *center = [self vector:@"inputCenter" default:[CIVector vectorWithX:150 Y:150]];
        double angle = [self number:@"inputAngle" default:0], width = fmax([self number:@"inputWidth" default:6], 1);
        double sharp = [self number:@"inputSharpness" default:0.7];
        double ca = cos(angle), sa = sin(angle);
        for (size_t y = 0; y < src.h; y++)
            for (size_t x = 0; x < src.w; x++) {
                float *q = p + (y * src.w + x) * 4;
                double ix = rect.origin.x + x + 0.5 - center.X, iy = rect.origin.y + rect.size.height - y - 0.5 - center.Y;
                double u = (ix * ca + iy * sa) / width * 2 * M_PI, v = (-ix * sa + iy * ca) / width * 2 * M_PI;
                double pattern = (sin(u) * sin(v) + 1) / 2;
                for (int c = 0; c < 3; c++) {
                    double val = q[3] > 0 ? q[c] / q[3] : 0;
                    double t = (val - pattern) / fmax(1 - sharp, 0.01) * 0.5 + 0.5;
                    q[c] = (float)fmin(fmax(t, 0), 1) * q[3];
                }
            }
        return ReefImageFromBitmap(src);
    }

    // Distortions: every output pixel samples the input at a warped position.
    CIVector *center = [self vector:@"inputCenter" default:[CIVector vectorWithX:150 Y:150]];
    double radius = [self number:@"inputRadius" default:[n isEqualToString:@"CICircleSplashDistortion"] ? 150 : 300];
    double scale = [self number:@"inputScale" default:0.5];
    double angle = [self number:@"inputAngle" default:[n isEqualToString:@"CITwirlDistortion"] ? M_PI : 0];
    double kcount = [self number:@"inputCount" default:6];
    ReefBitmap out = { src.w, src.h, rect, malloc(count * 4 * sizeof(float)) };
    for (size_t y = 0; y < src.h; y++)
        for (size_t x = 0; x < src.w; x++) {
            double px = rect.origin.x + x + 0.5, py = rect.origin.y + rect.size.height - y - 0.5;
            double dx = px - center.X, dy = py - center.Y, d = hypot(dx, dy);
            double sx = px, sy = py;
            if ([n isEqualToString:@"CITwirlDistortion"]) {
                if (d < radius) {
                    double t = 1 - d / radius, a = angle * t * t;
                    sx = center.X + dx * cos(a) - dy * sin(a);
                    sy = center.Y + dx * sin(a) + dy * cos(a);
                }
            } else if ([n isEqualToString:@"CIBumpDistortion"] || [n isEqualToString:@"CIPinchDistortion"]) {
                if (d < radius && d > 0) {
                    double t = d / radius;
                    double f = [n isEqualToString:@"CIBumpDistortion"] ? 1 - scale * (1 - t * t) * (1 - t * t)
                                                                       : pow(sin(M_PI_2 * t), scale);
                    sx = center.X + dx * f;
                    sy = center.Y + dy * f;
                }
            } else if ([n isEqualToString:@"CICircleSplashDistortion"]) {
                if (d > radius) {
                    sx = center.X + dx / d * radius;
                    sy = center.Y + dy / d * radius;
                }
            } else if ([n isEqualToString:@"CIKaleidoscope"]) {
                double seg = M_PI / fmax(kcount, 1), a = atan2(dy, dx) - angle;
                a = fmod(a, 2 * seg);
                if (a < 0) a += 2 * seg;
                if (a > seg) a = 2 * seg - a;
                a += angle;
                sx = center.X + d * cos(a);
                sy = center.Y + d * sin(a);
            }
            ReefSample(&src, sx, sy, out.p + (y * src.w + x) * 4);
        }
    free(src.p);
    return ReefImageFromBitmap(out);
}
@end

// Debug aid: REEF_CI_OFF="CIName,CIName" leaves those filters to Reef's CIFilter (input passed through).
static BOOL ReefPixelFilterEnabled(NSString *name)
{
    if (!name || ![ReefPixelFilterNames() containsObject:name]) return NO;
    const char *off = getenv("REEF_CI_OFF");
    if (off && [[[NSString stringWithUTF8String:off] componentsSeparatedByString:@","] containsObject:name]) return NO;
    if (getenv("REEF_CI_LOG")) fprintf(stderr, "[ci] filter %s\n", name.UTF8String);
    return YES;
}

__attribute__((constructor)) static void ReefPixelFiltersInstall(void)
{
    Class meta = object_getClass([CIFilter class]);
    {
        SEL sel = @selector(filterWithName:);
        Method m = class_getInstanceMethod(meta, sel);
        CIFilter *(*original)(id, SEL, NSString *) = (void *)method_getImplementation(m);
        method_setImplementation(m, imp_implementationWithBlock(^CIFilter *(id cls, NSString *name) {
            if (ReefPixelFilterEnabled(name)) {
                ReefPixelFilter *f = [ReefPixelFilter new];
                f.reefName = name;
                return f;
            }
            return original(cls, sel, name);
        }));
    }
    {
        SEL sel = @selector(filterWithName:withInputParameters:);
        Method m = class_getInstanceMethod(meta, sel);
        CIFilter *(*original)(id, SEL, NSString *, NSDictionary *) = (void *)method_getImplementation(m);
        method_setImplementation(m, imp_implementationWithBlock(^CIFilter *(id cls, NSString *name, NSDictionary *params) {
            if (ReefPixelFilterEnabled(name)) {
                ReefPixelFilter *f = [ReefPixelFilter new];
                f.reefName = name;
                for (NSString *key in params) [f setValue:params[key] forKey:key];
                return f;
            }
            return original(cls, sel, name, params);
        }));
    }
}
