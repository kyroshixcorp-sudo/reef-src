// SPDX-FileCopyrightText: 2026 Alexandru Balan
// SPDX-License-Identifier: BSD-2-Clause
// PDFKit notification names Preview (macOS 26) imports that Reef lacked; values read on the Mac VM (dlsym).
#import <Foundation/Foundation.h>

NSString *const PDFAnnotationPropertiesChangedNotification = @"PDFAnnotationPropertiesChangedNotificationNotification";
NSString *const PDFDocumentDidEndPageWriteNotification = @"PDFDidEndPageWrite";
NSString *const PDFDocumentDidUnlockNotification = @"PDFDocumentDidUnlock";
NSString *const PDFPageAnnotationAddedNotification = @"PDFPageAnnotationAddedNotificationNotification";
NSString *const PDFPageAnnotationRemovedNotification = @"PDFPageAnnotationRemovedNotificationNotification";
NSString *const PDFPageDrawingCompleteNotification = @"PDFPageDrawingComplete";
NSString *const PDFViewAnnotationHitNotification = @"PDFViewAnnotationHit";
NSString *const PDFViewAnnotationsDidChangeNotification = @"PDFViewAnnotationsDidChange";
NSString *const kPDFDocumentWriteOption_UseAppendMode = @"PDFDocumentWriteOption_UseAppendMode";
