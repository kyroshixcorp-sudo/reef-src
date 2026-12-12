// SPDX-FileCopyrightText: 2026 Alexandru Balan
// SPDX-License-Identifier: BSD-2-Clause
//
// CoreVideo functions Photo Booth imports. Reef has no OpenGL buffers or textures: their type identifiers are their
// own and no object is ever of them.

#define GL_SILENCE_DEPRECATION 1
#include <CoreVideo/CoreVideo.h>

OSType CVImageBufferGetPixelFormatType(CVImageBufferRef buffer)
{
    return buffer && CFGetTypeID(buffer) == CVPixelBufferGetTypeID() ? CVPixelBufferGetPixelFormatType(buffer) : 0;
}

static CFTypeID ReefNewTypeID(void)
{
    // a type identifier no CoreFoundation object has
    static CFTypeID next = 0x7fff0000;
    return __atomic_fetch_add(&next, 1, __ATOMIC_RELAXED);
}
CFTypeID CVOpenGLBufferGetTypeID(void)
{
    static CFTypeID type;
    if (!type) type = ReefNewTypeID();
    return type;
}
CFTypeID CVOpenGLTextureGetTypeID(void)
{
    static CFTypeID type;
    if (!type) type = ReefNewTypeID();
    return type;
}
CFDictionaryRef CVOpenGLBufferGetAttributes(CVOpenGLBufferRef buffer) { return NULL; }
void CVOpenGLTextureCacheRelease(CVOpenGLTextureCacheRef cache) { if (cache) CFRelease(cache); }
void CVOpenGLTextureGetCleanTexCoords(CVOpenGLTextureRef texture, GLfloat lowerLeft[2], GLfloat lowerRight[2], GLfloat upperRight[2], GLfloat upperLeft[2])
{
    if (lowerLeft) { lowerLeft[0] = 0; lowerLeft[1] = 0; }
    if (lowerRight) { lowerRight[0] = 1; lowerRight[1] = 0; }
    if (upperRight) { upperRight[0] = 1; upperRight[1] = 1; }
    if (upperLeft) { upperLeft[0] = 0; upperLeft[1] = 1; }
}
Boolean CVOpenGLTextureIsFlipped(CVOpenGLTextureRef texture) { return false; }
