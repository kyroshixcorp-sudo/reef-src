// SPDX-FileCopyrightText: 2026 Alexandru Balan
// SPDX-License-Identifier: BSD-2-Clause
//
// Built-in Core Image filters that Reef's CIFilter answered with its input unchanged, rendered on the CPU: blurs and
// glows (CIGaussianBlur, CIBloom, CIGloom), colour (CIColorPosterize, CIVignette, CIDotScreen), compositing
// (CISourceOverCompositing, CIMultiplyCompositing, CIOverlayBlendMode, CIBlendWithMask) and distortions (CITwirlDistortion, CIBumpDistortion, CIPinchDistortion, CICircleSplashDistortion,
// CIKaleidoscope). Photo Booth builds its Glow, Comic Book, Thermal Camera, X-Ray and page 3 distortion effects from
// these (the filter names are in its binary). Parameters, defaults and formulas follow Apple's Core Image Filter
// Reference; images are 8-bit premultiplied RGBA, so results are close to, not bit-identical with, macOS.
// CIColorControls, CIColorInvert and CITemperatureAndTint work in linear light as on macOS (see
// -reefLinearColorFilter:); CIColorDodgeBlendMode is written but not enabled (it turned Color Pencil white).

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
                   @"CIBumpDistortion", @"CIPinchDistortion", @"CICircleSplashDistortion", @"CIKaleidoscope",
                   @"CIColorControls", @"CIColorInvert", @"CITemperatureAndTint", @"CIColorDodgeBlendMode",
                   @"CIAffineTile", @"CIMotionBlur" ];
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

// Rows of a bitmap in parallel on the utility queue (Core Image on macOS runs its kernels on the GPU; the CPU
// stand-ins here use the cores, so a camera frame is not limited to one).
static void ReefForRows(size_t rows, void (^body)(size_t row))
{
    size_t chunk = 16, n = (rows + chunk - 1) / chunk;
    dispatch_apply(n, dispatch_get_global_queue(QOS_CLASS_UTILITY, 0), ^(size_t k) {
        for (size_t r = k * chunk; r < rows && r < (k + 1) * chunk; r++) body(r);
    });
}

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


// Colour filters work in Core Image's working space, linear sRGB with values outside 0...1 kept (measured on macOS 26
// in the Mac VM with kCIFormatRGBAf renders in extended linear sRGB):
// - CIColorControls: x = mix(luminance, rgb, saturation) with Rec. 709 weights (0.2125, 0.7154, 0.0721), then
//   (x - 0.5) * contrast + 0.5 + brightness (grey 0.5 with brightness 0.1, contrast 1.25 -> 0.6; saturation 0,
//   brightness -1, contrast 2.45: luminance 1 -> 0.725, 0.2125 -> -1.2044).
// - CIColorInvert: 1 - x per channel (linear: sRGB grey 0.5 inverts to a light grey).
// - CITemperatureAndTint: a 3x3 matrix per neutral/target pair. Only the pair Photo Booth's Thermal Camera passes is
//   known (6500/500 -> 1000/300, columns measured on the VM); other pairs pass the image through as before.
// The 8-bit result is clamped; the unclamped linear values ride along with the image, so the next of these filters
// that gets exactly that image (Thermal: CITemperatureAndTint then CIColorControls) continues from them, as Core
// Image's float pipeline does.
static const void *kReefLinearKey = &kReefLinearKey;
static CIFilter *(*ReefOriginalFilterWithName)(id, SEL, NSString *);
static const void *kReefTiledKey = &kReefTiledKey;
static const void *kReefMotionKey = &kReefMotionKey;
static float ReefToLinear(float v) { return v <= 0.04045f ? v / 12.92f : powf((v + 0.055f) / 1.055f, 2.4f); }
static float ReefToSRGB(float v)
{
    v = fminf(fmaxf(v, 0), 1);
    return v <= 0.0031308f ? v * 12.92f : 1.055f * powf(v, 1 / 2.4f) - 0.055f;
}
- (CIImage *)reefLinearColorFilter:(CIImage *)input
{
    NSString *n = _reefName;
    CGRect rect = CGRectIntegral(input.extent);
    if (CGRectIsEmpty(rect) || ReefIsHuge(rect)) return input;
    // Images much larger than a camera frame (a distortion's output before Photo Booth crops it) would take seconds
    // per frame on the CPU: those go to Reef's own filter as before.
    if (getenv("REEF_CI_LOG")) fprintf(stderr, "[ci] %s rect %s\n", n.UTF8String, NSStringFromRect(NSRectFromCGRect(rect)).UTF8String);
    if (rect.size.width * rect.size.height > 4096.0 * 2304.0 && ReefOriginalFilterWithName) {
        CIFilter *native = ReefOriginalFilterWithName([CIFilter class], @selector(filterWithName:), n);
        for (NSString *key in _reefValues) [native setValue:_reefValues[key] forKey:key];
        return native.outputImage ?: input;
    }
    double m[9] = { 1, 0, 0, 0, 1, 0, 0, 0, 1 };
    if ([n isEqualToString:@"CITemperatureAndTint"]) {
        CIVector *from = [self vector:@"inputNeutral" default:[CIVector vectorWithX:6500 Y:0]];
        CIVector *to = [self vector:@"inputTargetNeutral" default:[CIVector vectorWithX:6500 Y:0]];
        if (!(from.X == 6500 && from.Y == 500 && to.X == 1000 && to.Y == 300)) return input;
        const double thermal[9] = { 1.9800, 1.3542, 0.3473, -0.1004, 0.5881, 0.2886, -0.1373, -0.4549, -4.6127 };
        memcpy(m, thermal, sizeof m);
    }
    size_t count = (size_t)rect.size.width * (size_t)rect.size.height;
    NSData *carried = objc_getAssociatedObject(input, kReefLinearKey);
    float *lin = malloc(count * 4 * sizeof(float));
    if (carried.length == count * 4 * sizeof(float)) memcpy(lin, carried.bytes, carried.length);
    else {
        ReefBitmap src = ReefRender(input, rect);
        float *sp = src.p;
        ReefForRows(src.h, ^(size_t row) {
            for (size_t i = row * src.w; i < (row + 1) * src.w; i++) {
                float a = sp[i * 4 + 3];
                for (int c = 0; c < 3; c++) lin[i * 4 + c] = a > 0 ? ReefToLinear(sp[i * 4 + c] / a) : 0;
                lin[i * 4 + 3] = a;
            }
        });
        free(src.p);
    }
    double sat = [self number:@"inputSaturation" default:1], bright = [self number:@"inputBrightness" default:0];
    double contrast = [self number:@"inputContrast" default:1];
    ReefBitmap out = { (size_t)rect.size.width, (size_t)rect.size.height, rect, malloc(count * 4 * sizeof(float)) };
    int kind = [n isEqualToString:@"CIColorControls"] ? 1 : [n isEqualToString:@"CIColorInvert"] ? 2 : 0;
    float *outp = out.p;
    const double *mp = m;
    ReefForRows(out.h, ^(size_t row) {
    for (size_t i = row * out.w; i < (row + 1) * out.w; i++) {
        float *q = lin + i * 4;
        double r = q[0], g = q[1], b = q[2];
        if (kind == 1) {
            double l = 0.2125 * r + 0.7154 * g + 0.0721 * b;
            r = (l + (r - l) * sat - 0.5) * contrast + 0.5 + bright;
            g = (l + (g - l) * sat - 0.5) * contrast + 0.5 + bright;
            b = (l + (b - l) * sat - 0.5) * contrast + 0.5 + bright;
        } else if (kind == 2) {
            r = 1 - r, g = 1 - g, b = 1 - b;
        } else {
            double x = mp[0] * r + mp[1] * g + mp[2] * b, y = mp[3] * r + mp[4] * g + mp[5] * b, z = mp[6] * r + mp[7] * g + mp[8] * b;
            r = x, g = y, b = z;
        }
        q[0] = (float)r, q[1] = (float)g, q[2] = (float)b;
        float a = q[3];
        for (int c = 0; c < 3; c++) outp[i * 4 + c] = ReefToSRGB(q[c]) * a;
        outp[i * 4 + 3] = a;
    }
    });
    CIImage *image = ReefImageFromBitmap(out);
    objc_setAssociatedObject(image, kReefLinearKey, [NSData dataWithBytesNoCopy:lin length:count * 4 * sizeof(float)],
                             OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    return image;
}

// CIAffineTile repeats the image over the whole plane (infinite extent on macOS). Here whole tiles cover at least
// 1920x1440 pixels from the tile's origin, enough for the camera frames the result is cropped to. The transform's scale
// changes the tile size; a transform with a zero scale (Photo Booth's pencil shading passes one) keeps the image's.
// The tiled image remembers its tile (kReefTileCellKey), so a filter that works on the whole plane, such as
// CIMotionBlur, can work on one tile instead: a tiled plane stays periodic.
static const void *kReefTileCellKey = &kReefTileCellKey;

// Whole tiles of the bitmap `cell` (tw x th, RGBA8, row 0 at the top) from the tile's origin, as a CIImage.
static CIImage *ReefTiledImage(const uint8_t *cell, size_t tw, size_t th, CGRect tile)
{
    size_t nx = (size_t)ceil(1920.0 / tw), ny = (size_t)ceil(1440.0 / th);
    size_t w = tw * nx, h = th * ny;
    CFMutableDataRef data = CFDataCreateMutable(NULL, w * h * 4);
    CFDataSetLength(data, w * h * 4);
    uint8_t *px = CFDataGetMutableBytePtr(data);
    for (size_t y = 0; y < h; y++)
        for (size_t i = 0; i < nx; i++) memcpy(px + (y * w + i * tw) * 4, cell + (y % th) * tw * 4, tw * 4);
    CGDataProviderRef provider = CGDataProviderCreateWithCFData(data);
    CFRelease(data);
    CGColorSpaceRef space = CGColorSpaceCreateDeviceRGB();
    CGImageRef cg = CGImageCreate(w, h, 8, 32, w * 4, space, kCGImageAlphaPremultipliedLast, provider, NULL, false, kCGRenderingIntentDefault);
    CGDataProviderRelease(provider);
    CGColorSpaceRelease(space);
    // Rows of whole tiles from the tile's own origin, so the pattern lines up as on macOS.
    CIImage *out = [[CIImage imageWithCGImage:cg] imageByApplyingTransform:CGAffineTransformMakeTranslation(tile.origin.x, tile.origin.y)];
    CGImageRelease(cg);
    return out;
}

- (CIImage *)reefAffineTile:(CIImage *)input
{
    CGRect tile = CGRectIntegral(input.extent);
    if (CGRectIsEmpty(tile) || ReefIsHuge(tile)) return input;
    // Photo Booth tiles the same still image for every frame: the result is kept with that image.
    CIImage *cached = objc_getAssociatedObject(input, kReefTiledKey);
    if (cached) return cached;
    id t = _reefValues[@"inputTransform"];
    CGAffineTransform m = CGAffineTransformIdentity;
    if ([t isKindOfClass:[NSAffineTransform class]]) {
        NSAffineTransformStruct a = [(NSAffineTransform *)t transformStruct];
        m = CGAffineTransformMake(a.m11, a.m12, a.m21, a.m22, 0, 0);
    } else if ([t isKindOfClass:[NSValue class]]) [(NSValue *)t getValue:&m size:sizeof m];
    m.tx = m.ty = 0;
    CIImage *one = fabs(m.a * m.d - m.b * m.c) > 1e-6 ? [input imageByApplyingTransform:m] : input;
    tile = CGRectIntegral(one.extent);
    size_t tw = (size_t)tile.size.width, th = (size_t)tile.size.height;
    NSMutableData *cell = [NSMutableData dataWithLength:tw * th * 4];
    CGColorSpaceRef space = CGColorSpaceCreateDeviceRGB();
    [[CIContext contextWithOptions:nil] render:one toBitmap:cell.mutableBytes rowBytes:tw * 4 bounds:tile format:kCIFormatRGBA8 colorSpace:space];
    CGColorSpaceRelease(space);
    CIImage *out = ReefTiledImage(cell.bytes, tw, th, tile);
    objc_setAssociatedObject(out, kReefTileCellKey, @[ cell, [NSValue valueWithRect:NSRectFromCGRect(tile)] ], OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    objc_setAssociatedObject(input, kReefTiledKey, out, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    return out;
}

// CIMotionBlur: the average along a line of 2 * radius through each pixel at inputAngle (Core Image weights the
// samples; a box is close for the pencil strokes Photo Booth makes with it). The result is kept with its input
// image, which Photo Booth's pencil shading passes unchanged for every frame. A tiled plane (CIAffineTile above) is
// blurred one tile at a time with the samples wrapping around the tile, which is what blurring the endless tiled
// plane gives, and tiled again: Color Pencil's first frame took seconds when the whole 1920x1440 plane was blurred.
static void ReefMotionBlurPixels(const float *src, float *out, size_t w, size_t h, double radius, double angle, BOOL wrap)
{
    int steps = (int)ceil(radius);
    double dx = cos(angle), dy = -sin(angle);
    dispatch_apply(h, dispatch_get_global_queue(QOS_CLASS_UTILITY, 0), ^(size_t y) {
        for (size_t x = 0; x < w; x++) {
            float acc[4] = { 0 };
            for (int k = -steps; k <= steps; k++) {
                long sx = lround(x + k * dx), sy = lround(y + k * dy);
                if (wrap) {
                    sx %= (long)w, sy %= (long)h;
                    if (sx < 0) sx += w;
                    if (sy < 0) sy += h;
                } else {
                    sx = sx < 0 ? 0 : sx >= (long)w ? (long)w - 1 : sx;
                    sy = sy < 0 ? 0 : sy >= (long)h ? (long)h - 1 : sy;
                }
                const float *q = src + ((size_t)sy * w + (size_t)sx) * 4;
                for (int c = 0; c < 4; c++) acc[c] += q[c];
            }
            for (int c = 0; c < 4; c++) out[(y * w + x) * 4 + c] = acc[c] / (2 * steps + 1);
        }
    });
}

- (CIImage *)reefMotionBlur:(CIImage *)input
{
    double radius = [self number:@"inputRadius" default:20], angle = [self number:@"inputAngle" default:0];
    NSString *key = [NSString stringWithFormat:@"%g/%g", radius, angle];
    NSDictionary *cached = objc_getAssociatedObject(input, kReefMotionKey);
    if (cached[key]) return cached[key];
    CGRect rect = CGRectIntegral(input.extent);
    if (CGRectIsEmpty(rect) || ReefIsHuge(rect) || radius < 1) return input;
    CIImage *result;
    NSArray *tiled = objc_getAssociatedObject(input, kReefTileCellKey);
    if (tiled) {
        NSData *cell = tiled[0];
        CGRect tile = NSRectToCGRect([tiled[1] rectValue]);
        size_t tw = (size_t)tile.size.width, th = (size_t)tile.size.height, n = tw * th * 4;
        const uint8_t *px = cell.bytes;
        float *src = malloc(n * sizeof(float)), *out = malloc(n * sizeof(float));
        for (size_t i = 0; i < n; i++) src[i] = px[i] / 255.f;
        ReefMotionBlurPixels(src, out, tw, th, radius, angle, YES);
        uint8_t *blurred = malloc(n);
        for (size_t i = 0; i < n; i++) blurred[i] = (uint8_t)lrintf(fminf(fmaxf(out[i], 0), 1) * 255);
        free(src);
        free(out);
        result = ReefTiledImage(blurred, tw, th, tile);
        free(blurred);
    } else {
        ReefBitmap src = ReefRender(input, rect);
        ReefBitmap out = { src.w, src.h, rect, calloc(src.w * src.h * 4, sizeof(float)) };
        ReefMotionBlurPixels(src.p, out.p, src.w, src.h, radius, angle, NO);
        free(src.p);
        result = ReefImageFromBitmap(out);
    }
    objc_setAssociatedObject(input, kReefMotionKey, @{ key : result }, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    return result;
}

- (CIImage *)outputImage
{
    CIImage *input = _reefValues[kCIInputImageKey];
    CIImage *background = _reefValues[kCIInputBackgroundImageKey];
    NSString *n = _reefName;
    BOOL blend = [n hasSuffix:@"Compositing"] || [n hasSuffix:@"BlendMode"] || [n isEqualToString:@"CIBlendWithMask"];
    if (!input) return blend ? background : nil;
    if (blend && !background) return input;
    if ([n isEqualToString:@"CIAffineTile"]) return [self reefAffineTile:input];
    if ([n isEqualToString:@"CIMotionBlur"]) return [self reefMotionBlur:input];
    if ([n isEqualToString:@"CIColorControls"] || [n isEqualToString:@"CIColorInvert"] || [n isEqualToString:@"CITemperatureAndTint"])
        return [self reefLinearColorFilter:input];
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
        // The filter is looked up once, not per pixel (a string comparison per pixel cost more than the blend).
        int kind = [n isEqualToString:@"CISourceOverCompositing"] ? 1 : [n isEqualToString:@"CIMultiplyCompositing"] ? 2
                 : [n isEqualToString:@"CIBlendWithMask"] ? 3 : [n isEqualToString:@"CIOverlayBlendMode"] ? 4 : 0;
        if (kind == 3) mask = ReefRender(_reefValues[@"inputMaskImage"], rect);
        ReefForRows(src.h, ^(size_t row) {
        for (size_t i = row * src.w; i < (row + 1) * src.w; i++) {
            float *s = p + i * 4, *d = bg.p + i * 4, sa = s[3], da = d[3];
            float o[4];
            if (kind == 1) {
                for (int c = 0; c < 4; c++) o[c] = s[c] + d[c] * (1 - sa);
            } else if (kind == 2) {
                for (int c = 0; c < 3; c++) o[c] = s[c] * d[c] + s[c] * (1 - da) + d[c] * (1 - sa);
                o[3] = sa + da - sa * da;
            } else if (kind == 3) {
                float *m = mask.p + i * 4;
                float k = 0.2125f * m[0] + 0.7154f * m[1] + 0.0721f * m[2];
                for (int c = 0; c < 4; c++) o[c] = s[c] * k + d[c] * (1 - k);
            } else {
                // Separable blend modes (PDF / W3C formulas) on unpremultiplied colours.
                BOOL overlay = kind == 4;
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
        });
        free(bg.p);
        free(mask.p);
        return ReefImageFromBitmap(src);
    }

    if ([n isEqualToString:@"CIGaussianBlur"] || [n isEqualToString:@"CIBloom"] || [n isEqualToString:@"CIGloom"]) {
        float *blur = ReefBlurred(&src, [self number:@"inputRadius" default:10]);
        double intensity = [self number:@"inputIntensity" default:[n isEqualToString:@"CIGaussianBlur"] ? 1 : 0.5];
        BOOL gaussian = [n isEqualToString:@"CIGaussianBlur"], bloom = [n isEqualToString:@"CIBloom"];
        for (size_t i = 0; i < count * 4; i++) {
            if (gaussian) p[i] = blur[i];
            else if ((i & 3) == 3) continue;
            else if (bloom) p[i] = p[i] + (float)intensity * blur[i] * (1 - p[i]) * 2;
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
        ReefForRows(src.h, ^(size_t y) {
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
        });
        return ReefImageFromBitmap(src);
    }

    // Distortions: every output pixel samples the input at a warped position.
    CIVector *center = [self vector:@"inputCenter" default:[CIVector vectorWithX:150 Y:150]];
    double radius = [self number:@"inputRadius" default:[n isEqualToString:@"CICircleSplashDistortion"] ? 150 : 300];
    double scale = [self number:@"inputScale" default:0.5];
    double angle = [self number:@"inputAngle" default:[n isEqualToString:@"CITwirlDistortion"] ? M_PI : 0];
    double kcount = [self number:@"inputCount" default:6];
    ReefBitmap out = { src.w, src.h, rect, malloc(count * 4 * sizeof(float)) };
    int kind = [n isEqualToString:@"CITwirlDistortion"] ? 1 : [n isEqualToString:@"CIBumpDistortion"] ? 2
             : [n isEqualToString:@"CIPinchDistortion"] ? 3 : [n isEqualToString:@"CICircleSplashDistortion"] ? 4
             : [n isEqualToString:@"CIKaleidoscope"] ? 5 : 0;
    double cX = center.X, cY = center.Y;
    ReefBitmap *srcp = &src;
    ReefForRows(src.h, ^(size_t y) {
        for (size_t x = 0; x < srcp->w; x++) {
            double px = rect.origin.x + x + 0.5, py = rect.origin.y + rect.size.height - y - 0.5;
            double dx = px - cX, dy = py - cY, d = hypot(dx, dy);
            double sx = px, sy = py;
            if (kind == 1) {
                if (d < radius) {
                    double t = 1 - d / radius, a = angle * t * t;
                    sx = cX + dx * cos(a) - dy * sin(a);
                    sy = cY + dx * sin(a) + dy * cos(a);
                }
            } else if (kind == 2 || kind == 3) {
                if (d < radius && d > 0) {
                    double t = d / radius;
                    double f = kind == 2 ? 1 - scale * (1 - t * t) * (1 - t * t)
                                                                       : pow(sin(M_PI_2 * t), scale);
                    sx = cX + dx * f;
                    sy = cY + dy * f;
                }
            } else if (kind == 4) {
                if (d > radius) {
                    sx = cX + dx / d * radius;
                    sy = cY + dy / d * radius;
                }
            } else if (kind == 5) {
                double seg = M_PI / fmax(kcount, 1), a = atan2(dy, dx) - angle;
                a = fmod(a, 2 * seg);
                if (a < 0) a += 2 * seg;
                if (a > seg) a = 2 * seg - a;
                a += angle;
                sx = cX + d * cos(a);
                sy = cY + d * sin(a);
            }
            ReefSample(srcp, sx, sy, out.p + (y * srcp->w + x) * 4);
        }
    });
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
        ReefOriginalFilterWithName = original;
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
