// SPDX-FileCopyrightText: 2026 Alexandru Balan
// SPDX-License-Identifier: BSD-2-Clause
//
// Core Image contexts on a Metal device (macOS 10.11/10.13 API) and rendering into a Metal texture. Photo Booth draws
// its live preview this way: +[CIContext contextWithMTLCommandQueue:options:], then for every frame a render pass that
// clears the CAMetalLayer drawable's texture and -render:toMTLTexture:commandBuffer:bounds:colorSpace: into it.
// Reef's CIContext renders on the CPU, so the image is rendered to memory and a blit encoded on the command buffer
// copies it into the texture, after the work already encoded there (as Core Image's own encoded work would run).
// Texture row 0 is the top row of the rendered bounds: Metal's texture origin is at the top left and Core Image
// renders into it upright (Apple's MTKView samples render straight into drawable.texture and show the image upright;
// Photo Booth's preview on Apple hardware is upright with only its (-s, s) mirror). An earlier Mac VM probe saw the
// opposite, but the VM's Metal is paravirtual.

#import <CoreImage/CoreImage.h>
#import <Metal/Metal.h>
#import <objc/runtime.h>

static char kReefMetalDevice;

@implementation CIContext (ReefMetal)
+ (CIContext *)contextWithMTLDevice:(id<MTLDevice>)device
{
    return [self contextWithMTLDevice:device options:nil];
}
+ (CIContext *)contextWithMTLDevice:(id<MTLDevice>)device options:(NSDictionary<CIContextOption, id> *)options
{
    CIContext *context = [self contextWithOptions:options];
    if (context) objc_setAssociatedObject(context, &kReefMetalDevice, device, OBJC_ASSOCIATION_RETAIN);
    return context;
}
+ (CIContext *)contextWithMTLCommandQueue:(id<MTLCommandQueue>)queue options:(NSDictionary<CIContextOption, id> *)options
{
    return [self contextWithMTLDevice:queue.device options:options];
}

- (void)render:(CIImage *)image toMTLTexture:(id<MTLTexture>)texture commandBuffer:(id<MTLCommandBuffer>)commandBuffer
        bounds:(CGRect)bounds colorSpace:(CGColorSpaceRef)colorSpace
{
    if (!image || !texture || CGRectIsEmpty(bounds)) return;
    MTLPixelFormat pixelFormat = texture.pixelFormat;
    CIFormat format;
    if (pixelFormat == MTLPixelFormatBGRA8Unorm || pixelFormat == MTLPixelFormatBGRA8Unorm_sRGB) format = kCIFormatBGRA8;
    else if (pixelFormat == MTLPixelFormatRGBA8Unorm || pixelFormat == MTLPixelFormatRGBA8Unorm_sRGB) format = kCIFormatRGBA8;
    else {
        if (getenv("REEF_AV_LOG")) fprintf(stderr, "[ci] render:toMTLTexture: pixel format %lu not handled\n", (unsigned long)pixelFormat);
        return;
    }
    NSUInteger width = MIN((NSUInteger)CGRectGetWidth(bounds), texture.width);
    NSUInteger height = MIN((NSUInteger)CGRectGetHeight(bounds), texture.height);
    if (!width || !height) return;
    size_t rowBytes = width * 4;
    uint8_t *top = malloc(rowBytes * height);
    if (!top) return;
    CGRect rendered = CGRectMake(bounds.origin.x, bounds.origin.y, width, height);
    // Row 0 of the bitmap is the top of `rendered`, as the texture wants it.
    [self render:image toBitmap:top rowBytes:rowBytes bounds:rendered format:format colorSpace:colorSpace];
    id<MTLDevice> device = commandBuffer.device ?: texture.device;
    id<MTLBuffer> buffer = [device newBufferWithLength:rowBytes * height options:MTLResourceStorageModeShared];
    uint8_t *bottom = buffer.contents;
    if (!bottom) {
        free(top);
        return;
    }
    memcpy(bottom, top, rowBytes * height);
    free(top);
    if (commandBuffer) {
        id<MTLBlitCommandEncoder> blit = [commandBuffer blitCommandEncoder];
        [blit copyFromBuffer:buffer sourceOffset:0 sourceBytesPerRow:rowBytes sourceBytesPerImage:rowBytes * height
                  sourceSize:MTLSizeMake(width, height, 1) toTexture:texture destinationSlice:0 destinationLevel:0
           destinationOrigin:MTLOriginMake(0, 0, 0)];
        [blit endEncoding];
    } else {
        [texture replaceRegion:MTLRegionMake2D(0, 0, width, height) mipmapLevel:0 withBytes:bottom bytesPerRow:rowBytes];
    }
}

- (void)render:(CIImage *)image toMTLTexture:(id<MTLTexture>)texture commandBuffer:(id<MTLCommandBuffer>)commandBuffer
        bounds:(CGRect)bounds
{
    CGColorSpaceRef space = CGColorSpaceCreateDeviceRGB();
    [self render:image toMTLTexture:texture commandBuffer:commandBuffer bounds:bounds colorSpace:space];
    CGColorSpaceRelease(space);
}
@end

// Reef's CPU context keeps no caches; both exist on macOS (observed on macOS 26) and Photo Booth calls them.
@implementation CIContext (ReefCaches)
- (void)reclaimResources {}
- (void)clearCaches {}
@end
