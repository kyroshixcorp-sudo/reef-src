// SPDX-FileCopyrightText: 2026 Alexandru Balan
// SPDX-License-Identifier: BSD-2-Clause
// AnnotationKit (private): Markup for Preview and Quick Look. Reef has no markup yet: the classes Preview links exist
// with the superclass chain of macOS 26 and no annotations, so a document opens without its markup layer
// (Preview adds a new AKPageModelController per page to an array; a missing class made that nil and threw).
// Class hierarchy and string values: probe on the macOS 26 Mac VM (objc_getClass / dlsym).
#import <Foundation/Foundation.h>

NSString *const AKAnnotationChangeObjectKey = @"com.apple.AnnotationKit.AKAnnotationChangeObjectKey";
NSString *const AKAnnotationPropertiesChangedNotification = @"com.apple.AnnotationKit.AKAnnotationPropertiesChangedNotification";
NSString *const AKAnnotationsAddedOrRemovedNotification = @"com.apple.AnnotationKit.AKAnnotationsAddedOrRemovedNotification";
NSString *const AKControllerSuggestedTouchBarItemChanged = @"AKControllerSuggestedTouchBarItemChanged";
NSString *const AKControllerWillTeardownNotification = @"AKControllerWillTeardownNotification";
NSString *const AKSelectionChangedNotification = @"com.apple.AnnotationKit.AKSelectionChangedNotification";
NSString *const AKStatisticsDocumentTypeImage = @"image";
NSString *const AKStatisticsDocumentTypePDF = @"pdf";
NSString *const AKTouchBarItemIdentifierHighlights = @"com.apple.AnnotationKit.TouchBarID.Highlights";
NSString *const AKTouchBarItemIdentifierMain = @"com.apple.AnnotationKit.TouchBarID.Main";

@interface AKController : NSObject
@end
@implementation AKController
@end

@interface AKPageModelController : NSObject
@end
@implementation AKPageModelController
@end

@interface AKAnnotation : NSObject
@end
@implementation AKAnnotation
@end

@interface AKStrokedAnnotation : AKAnnotation
@end
@implementation AKStrokedAnnotation
@end

@interface AKShapeAnnotation : AKStrokedAnnotation
@end
@implementation AKShapeAnnotation
@end

@interface AKArrowAnnotation : AKShapeAnnotation
@end
@implementation AKArrowAnnotation
@end

@interface AKArrowShapeAnnotation : AKArrowAnnotation
@end
@implementation AKArrowShapeAnnotation
@end

@interface AKRectangularShapeAnnotation : AKShapeAnnotation
@end
@implementation AKRectangularShapeAnnotation
@end

@interface AKThoughtBubbleAnnotation : AKRectangularShapeAnnotation
@end
@implementation AKThoughtBubbleAnnotation
@end

@interface AKBorderMaskAnnotation : AKAnnotation
@end
@implementation AKBorderMaskAnnotation
@end

@interface AKImageAnnotation : AKAnnotation
@end
@implementation AKImageAnnotation
@end

@interface AKNoteAnnotation : AKAnnotation
@end
@implementation AKNoteAnnotation
@end
