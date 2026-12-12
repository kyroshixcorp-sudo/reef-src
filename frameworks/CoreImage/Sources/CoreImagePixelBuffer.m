// SPDX-FileCopyrightText: 2026 Alexandru Balan
// SPDX-License-Identifier: BSD-2-Clause
//
// CIImage from a Core Video pixel buffer (macOS 10.4 API): Photo Booth makes one from every camera frame it receives
// ('420v', what Reef's AVCaptureVideoDataOutput gives when asked for it). Reef's CIImage holds a CGImage, so the
// buffer is converted to RGB once: 32BGRA, 32ARGB, 2vuy, yuvs, 420v and 420f (BT.601, video or full range).
// The image keeps the buffer, as -[CIImage pixelBuffer] answers on macOS.

#import <CoreImage/CoreImage.h>
#import <CoreVideo/CoreVideo.h>
#import <objc/runtime.h>

static char kReefPixelBuffer;

static void releasePixels(void *info, const void *data, size_t size) { free((void *)data); }

static inline uint8_t clamp8(int v) { return v < 0 ? 0 : v > 255 ? 255 : (uint8_t)v; }

static inline void yuvToRGB(int y, int u, int v, BOOL fullRange, uint8_t *out)
{
    int c = fullRange ? y * 256 : (y - 16) * 298, d = u - 128, e = v - 128;
    if (fullRange) {
        out[0] = clamp8((c + 359 * e + 128) >> 8);
        out[1] = clamp8((c - 88 * d - 183 * e + 128) >> 8);
        out[2] = clamp8((c + 454 * d + 128) >> 8);
    } else {
        out[0] = clamp8((c + 409 * e + 128) >> 8);
        out[1] = clamp8((c - 100 * d - 208 * e + 128) >> 8);
        out[2] = clamp8((c + 516 * d + 128) >> 8);
    }
    out[3] = 255;
}

static CGImageRef ReefCreateCGImageFromPixelBuffer(CVPixelBufferRef buffer)
{
    if (!buffer) return NULL;
    OSType format = CVPixelBufferGetPixelFormatType(buffer);
    size_t width = CVPixelBufferGetWidth(buffer), height = CVPixelBufferGetHeight(buffer);
    if (!width || !height) return NULL;
    size_t rowBytes = width * 4;
    uint8_t *rgba = malloc(rowBytes * height);
    if (!rgba) return NULL;
    CVPixelBufferLockBaseAddress(buffer, kCVPixelBufferLock_ReadOnly);
    BOOL ok = YES;
    switch (format) {
    case kCVPixelFormatType_32BGRA:
    case kCVPixelFormatType_32ARGB: {
        const uint8_t *base = CVPixelBufferGetBaseAddress(buffer);
        size_t stride = CVPixelBufferGetBytesPerRow(buffer);
        for (size_t y = 0; y < height; y++) {
            const uint8_t *s = base + y * stride;
            uint8_t *o = rgba + y * rowBytes;
            for (size_t x = 0; x < width; x++, s += 4, o += 4) {
                if (format == kCVPixelFormatType_32BGRA) { o[0] = s[2]; o[1] = s[1]; o[2] = s[0]; o[3] = s[3]; }
                else { o[0] = s[1]; o[1] = s[2]; o[2] = s[3]; o[3] = s[0]; }
            }
        }
        break;
    }
    case kCVPixelFormatType_422YpCbCr8:       // '2vuy': Cb Y0 Cr Y1
    case kCVPixelFormatType_422YpCbCr8_yuvs: { // 'yuvs': Y0 Cb Y1 Cr
        const uint8_t *base = CVPixelBufferGetBaseAddress(buffer);
        size_t stride = CVPixelBufferGetBytesPerRow(buffer);
        BOOL uyvy = format == kCVPixelFormatType_422YpCbCr8;
        for (size_t y = 0; y < height; y++) {
            const uint8_t *s = base + y * stride;
            uint8_t *o = rgba + y * rowBytes;
            for (size_t x = 0; x < width; x += 2, s += 4) {
                int y0 = uyvy ? s[1] : s[0], y1 = uyvy ? s[3] : s[2];
                int u = uyvy ? s[0] : s[1], v = uyvy ? s[2] : s[3];
                yuvToRGB(y0, u, v, NO, o + x * 4);
                if (x + 1 < width) yuvToRGB(y1, u, v, NO, o + (x + 1) * 4);
            }
        }
        break;
    }
    case kCVPixelFormatType_420YpCbCr8BiPlanarVideoRange:
    case kCVPixelFormatType_420YpCbCr8BiPlanarFullRange: {
        BOOL full = format == kCVPixelFormatType_420YpCbCr8BiPlanarFullRange;
        const uint8_t *luma = CVPixelBufferGetBaseAddressOfPlane(buffer, 0);
        const uint8_t *chroma = CVPixelBufferGetBaseAddressOfPlane(buffer, 1);
        size_t lumaStride = CVPixelBufferGetBytesPerRowOfPlane(buffer, 0);
        size_t chromaStride = CVPixelBufferGetBytesPerRowOfPlane(buffer, 1);
        if (!luma || !chroma) { ok = NO; break; }
        for (size_t y = 0; y < height; y++) {
            const uint8_t *l = luma + y * lumaStride, *c = chroma + (y / 2) * chromaStride;
            uint8_t *o = rgba + y * rowBytes;
            for (size_t x = 0; x < width; x++)
                yuvToRGB(l[x], c[(x / 2) * 2], c[(x / 2) * 2 + 1], full, o + x * 4);
        }
        break;
    }
    default:
        ok = NO;
    }
    CVPixelBufferUnlockBaseAddress(buffer, kCVPixelBufferLock_ReadOnly);
    if (!ok) {
        free(rgba);
        return NULL;
    }
    CGDataProviderRef provider = CGDataProviderCreateWithData(NULL, rgba, rowBytes * height, releasePixels);
    CGColorSpaceRef space = CGColorSpaceCreateWithName(kCGColorSpaceSRGB);
    CGImageRef image = CGImageCreate(width, height, 8, 32, rowBytes, space,
                                     kCGImageAlphaNoneSkipLast | kCGBitmapByteOrderDefault, provider, NULL, false,
                                     kCGRenderingIntentDefault);
    CGColorSpaceRelease(space);
    CGDataProviderRelease(provider);
    return image;
}

@implementation CIImage (ReefPixelBuffer)
+ (CIImage *)imageWithCVPixelBuffer:(CVPixelBufferRef)buffer
{
    return [[self alloc] initWithCVPixelBuffer:buffer options:nil];
}
+ (CIImage *)imageWithCVPixelBuffer:(CVPixelBufferRef)buffer options:(NSDictionary *)options
{
    return [[self alloc] initWithCVPixelBuffer:buffer options:options];
}
+ (CIImage *)imageWithCVImageBuffer:(CVImageBufferRef)buffer
{
    return [[self alloc] initWithCVPixelBuffer:buffer options:nil];
}
+ (CIImage *)imageWithCVImageBuffer:(CVImageBufferRef)buffer options:(NSDictionary *)options
{
    return [[self alloc] initWithCVPixelBuffer:buffer options:options];
}
- (instancetype)initWithCVImageBuffer:(CVImageBufferRef)buffer
{
    return [self initWithCVPixelBuffer:buffer options:nil];
}
- (instancetype)initWithCVImageBuffer:(CVImageBufferRef)buffer options:(NSDictionary *)options
{
    return [self initWithCVPixelBuffer:buffer options:options];
}
- (instancetype)initWithCVPixelBuffer:(CVPixelBufferRef)buffer
{
    return [self initWithCVPixelBuffer:buffer options:nil];
}
- (instancetype)initWithCVPixelBuffer:(CVPixelBufferRef)buffer options:(NSDictionary *)options
{
    CGImageRef image = ReefCreateCGImageFromPixelBuffer(buffer);
    if (!image) {
        if (getenv("REEF_AV_LOG"))
            fprintf(stderr, "[ci] imageWithCVPixelBuffer: unsupported buffer %p\n", buffer);
        return nil;
    }
    self = [self initWithCGImage:image];
    CGImageRelease(image);
    if (self) objc_setAssociatedObject(self, &kReefPixelBuffer, (__bridge id)buffer, OBJC_ASSOCIATION_RETAIN);
    return self;
}
- (CVPixelBufferRef)pixelBuffer
{
    return (__bridge CVPixelBufferRef)objc_getAssociatedObject(self, &kReefPixelBuffer);
}
@end
