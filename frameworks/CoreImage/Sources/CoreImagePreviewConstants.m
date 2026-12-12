// SPDX-FileCopyrightText: 2026 Alexandru Balan
// SPDX-License-Identifier: BSD-2-Clause
// Core Image constants Preview (macOS 26) imports that Reef lacked; values read on the Mac VM (dlsym).
#import <Foundation/Foundation.h>

NSString *const kCICategoryInterlaced = @"CICategoryInterlaced";
NSString *const kCICategoryNonSquarePixels = @"CICategoryNonSquarePixels";
NSString *const kCIImageAuxiliaryHDRGainMap = @"kCIImageAuxiliaryHDRGainMap";
NSString *const kCIImageGenerateFlexGTC = @"kCIImageGenerateFlexGTC";
NSString *const kCIImageToneMapHDRtoSDR = @"kCIImageToneMapHDRtoSDR";
const int kCIFormatL16 = 1795;
const int kCIFormatRGB10 = 775;
const int kCIFormatRGBA16 = 1800;
