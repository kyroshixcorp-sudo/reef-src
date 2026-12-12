// SPDX-FileCopyrightText: 2026 Alexandru Balan
// SPDX-License-Identifier: BSD-2-Clause
//
// Core Image kernels written in the Core Image Kernel Language (+[CIKernel kernelWithString:], macOS 10.4) applied
// with -applyWithExtent:roiCallback:arguments: and -[CIWarpKernel applyWithExtent:roiCallback:inputImage:arguments:].
// Reef's Core Image renders on the CPU and has no compiler for that language; its apply methods answered nil. Here
// the kernels whose source is known are run natively, the same arithmetic as their source, one output pixel at a
// time with bilinear sampling: Photo Booth's fishEye and funHouse (Resources/fisheye.cikernel, stretch.cikernel) and
// CIMirrorEdge (mirroredge.cikernel). Other kernels still answer nil.

#import <CoreImage/CoreImage.h>
#import <objc/runtime.h>
#include <math.h>

static char kReefKernelSource;

typedef struct { const uint8_t *pixels; long width, height; double x0, y0; } ReefSampler;

// CI coordinates (origin bottom left of the image's extent) -> bilinear sample of the RGBA bitmap (row 0 = top).
static void ReefSample(const ReefSampler *s, double x, double y, double out[4])
{
    double fx = x - s->x0 - 0.5, fy = (s->height - 1) - (y - s->y0 - 0.5);
    long ix = (long)floor(fx), iy = (long)floor(fy);
    double ax = fx - ix, ay = fy - iy;
    for (int c = 0; c < 4; c++) out[c] = 0;
    for (int j = 0; j < 2; j++)
        for (int i = 0; i < 2; i++) {
            long px = ix + i, py = iy + j;
            if (px < 0) px = 0;
            if (py < 0) py = 0;
            if (px >= s->width) px = s->width - 1;
            if (py >= s->height) py = s->height - 1;
            double w = (i ? ax : 1 - ax) * (j ? ay : 1 - ay);
            const uint8_t *p = s->pixels + (py * s->width + px) * 4;
            for (int c = 0; c < 4; c++) out[c] += w * p[c];
        }
}

static double ReefSmoothstep(double e0, double e1, double x)
{
    double t = (x - e0) / (e1 - e0);
    t = t < 0 ? 0 : t > 1 ? 1 : t;
    return t * t * (3 - 2 * t);
}

static double ReefScalar(id v) { return [v respondsToSelector:@selector(doubleValue)] ? [v doubleValue] : 0; }

static CIImage *ReefRunKernel(NSString *source, CGRect extent, NSArray *args)
{
    BOOL fishEye = [source containsString:@"fishEye"], funHouse = [source containsString:@"funHouse"];
    if ((!fishEye && !funHouse) || args.count < 3) return nil;
    id first = args[0];
    // A sampler argument: Reef's CISampler keeps its image as its -definition.
    if ([first isKindOfClass:[CISampler class]]) first = [(CISampler *)first definition];
    if (![first isKindOfClass:[CIImage class]]) return nil;
    CIImage *input = first;
    CGRect inExtent = CGRectIntegral(input.extent);
    if (CGRectIsInfinite(inExtent) || CGRectIsEmpty(inExtent)) inExtent = CGRectIntegral(extent);
    long iw = (long)inExtent.size.width, ih = (long)inExtent.size.height;
    CGRect outRect = CGRectIntegral(extent);
    long ow = (long)outRect.size.width, oh = (long)outRect.size.height;
    if (iw <= 0 || ih <= 0 || ow <= 0 || oh <= 0) return nil;
    uint8_t *src = malloc(iw * ih * 4), *dst = malloc(ow * oh * 4);
    if (!src || !dst) { free(src); free(dst); return nil; }
    CGColorSpaceRef space = CGColorSpaceCreateDeviceRGB();
    [[CIContext contextWithOptions:nil] render:input toBitmap:src rowBytes:iw * 4 bounds:inExtent format:kCIFormatRGBA8 colorSpace:space];
    ReefSampler s = { src, iw, ih, inExtent.origin.x, inExtent.origin.y };
    CIVector *center = args[1];
    double cx = center.X, cy = center.Y;
    for (long row = 0; row < oh; row++) {
        double y = outRect.origin.y + (oh - 1 - row) + 0.5;
        for (long col = 0; col < ow; col++) {
            double x = outRect.origin.x + col + 0.5, sx = x, sy = y;
            if (fishEye) {
                double factor = ReefScalar(args[2]), vx = x - cx, vy = y - cy, d = sqrt(vx * vx + vy * vy);
                if (d > 0) {
                    double ux = vx / d, uy = vy / d;
                    d = 0.6 * d / (1.0 - (d * d) / (factor * factor));
                    sx = cx + d * ux;
                    sy = cy + d * uy;
                }
            } else if (args.count >= 5) {
                double p1 = ReefScalar(args[2]), p2 = ReefScalar(args[3]), p3 = ReefScalar(args[4]);
                double gx = ReefSmoothstep(0, 1, 1 - fmin(fmax(fabs(x - cx) / p1, 0), 1));
                double gy = ReefSmoothstep(0, 1, 1 - fmin(fmax(fabs(y - cy) / p1, 0), 1));
                // f = param2 * sin_((p - center.y) / param3), applied per component as the kernel's vec2 arithmetic
                double fx = p2 * sin((x - cy) / p3), fy = p2 * sin((y - cy) / p3);
                sx = x - fx * gx;
                sy = y - fy * gy;
            }
            double px[4];
            ReefSample(&s, sx, sy, px);
            uint8_t *o = dst + (row * ow + col) * 4;
            for (int c = 0; c < 4; c++) o[c] = (uint8_t)fmin(255, fmax(0, px[c] + 0.5));
        }
    }
    free(src);
    CFDataRef data = CFDataCreateWithBytesNoCopy(NULL, dst, ow * oh * 4, kCFAllocatorMalloc);
    CGDataProviderRef provider = CGDataProviderCreateWithCFData(data);
    CFRelease(data);
    CGImageRef cg = CGImageCreate(ow, oh, 8, 32, ow * 4, space, kCGImageAlphaPremultipliedLast, provider, NULL, false,
                                  kCGRenderingIntentDefault);
    CGDataProviderRelease(provider);
    CGColorSpaceRelease(space);
    CIImage *result = [[CIImage imageWithCGImage:cg] imageByApplyingTransform:CGAffineTransformMakeTranslation(outRect.origin.x, outRect.origin.y)];
    CGImageRelease(cg);
    return result;
}

__attribute__((constructor)) static void ReefKernelsInstall(void)
{
    Class meta = object_getClass([CIKernel class]);
    {
        SEL sel = @selector(kernelWithString:);
        Method m = class_getInstanceMethod(meta, sel);
        id (*original)(id, SEL, NSString *) = (void *)method_getImplementation(m);
        method_setImplementation(m, imp_implementationWithBlock(^id(id cls, NSString *source) {
            id kernel = original(cls, sel, source);
            if (kernel) objc_setAssociatedObject(kernel, &kReefKernelSource, source, OBJC_ASSOCIATION_COPY);
            return kernel;
        }));
    }
    {
        SEL sel = @selector(applyWithExtent:roiCallback:arguments:);
        Method m = class_getInstanceMethod([CIKernel class], sel);
        method_setImplementation(m, imp_implementationWithBlock(^CIImage *(id kernel, CGRect extent, id roi, NSArray *args) {
            return ReefRunKernel(objc_getAssociatedObject(kernel, &kReefKernelSource), extent, args);
        }));
    }
    {
        SEL sel = @selector(applyWithExtent:roiCallback:inputImage:arguments:);
        Method m = class_getInstanceMethod([CIWarpKernel class], sel);
        method_setImplementation(m, imp_implementationWithBlock(^CIImage *(id kernel, CGRect extent, id roi, CIImage *image, NSArray *args) {
            NSString *source = objc_getAssociatedObject(kernel, &kReefKernelSource);
            // CIMirrorEdge maps every destination point inside the image's own extent to itself (it only mirrors
            // points outside), and Photo Booth applies it with that extent.
            if ([source containsString:@"CIMirrorEdge"]) return [image imageByCroppingToRect:extent];
            return nil;
        }));
    }
}

// The original kernel API (macOS 10.4): -[CIFilter apply:arguments:options:] and the variadic -apply: (kernel, its
// arguments, then option key/value pairs, nil-terminated). The output covers kCIApplyOptionExtent when given, else the
// extent of kCIApplyOptionDefinition, else that of the first sampler or image argument.
static CGRect ReefApplyExtent(NSArray *args, NSDictionary *options)
{
    id extent = options[kCIApplyOptionExtent];
    if ([extent isKindOfClass:[NSArray class]] && [extent count] == 4)
        return CGRectMake([extent[0] doubleValue], [extent[1] doubleValue], [extent[2] doubleValue], [extent[3] doubleValue]);
    id definition = options[kCIApplyOptionDefinition] ?: args.firstObject;
    if ([definition isKindOfClass:[CISampler class]]) definition = [(CISampler *)definition definition];
    if ([definition respondsToSelector:@selector(extent)]) return [(CIImage *)definition extent];
    return CGRectNull;
}

@implementation CIFilter (ReefApplyKernel)
- (CIImage *)apply:(CIKernel *)kernel arguments:(NSArray *)args options:(NSDictionary *)options
{
    CGRect extent = ReefApplyExtent(args, options);
    if (CGRectIsNull(extent)) return nil;
    return ReefRunKernel(objc_getAssociatedObject(kernel, &kReefKernelSource), extent, args);
}
- (CIImage *)apply:(CIKernel *)kernel, ...
{
    NSMutableArray *args = [NSMutableArray array];
    NSMutableDictionary *options = [NSMutableDictionary dictionary];
    va_list ap;
    va_start(ap, kernel);
    id value;
    while ((value = va_arg(ap, id))) {
        if ([value isKindOfClass:[NSString class]] && [(NSString *)value hasPrefix:@"kCIApplyOption"]) {
            id option = va_arg(ap, id);
            if (option) options[value] = option;
            continue;
        }
        if ([value isEqual:kCIApplyOptionDefinition] || [value isEqual:kCIApplyOptionExtent] ||
            [value isEqual:kCIApplyOptionColorSpace] || [value isEqual:kCIApplyOptionUserInfo]) {
            id option = va_arg(ap, id);
            if (option) options[value] = option;
            continue;
        }
        [args addObject:value];
    }
    va_end(ap);
    return [self apply:kernel arguments:args options:options];
}
@end
