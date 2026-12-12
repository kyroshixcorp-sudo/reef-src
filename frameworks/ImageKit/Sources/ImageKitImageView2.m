// SPDX-FileCopyrightText: 2026 Alexandru Balan
// SPDX-License-Identifier: BSD-2-Clause
// IKImageView2 (private, macOS 26): the image view Preview subclasses (PVIKImageView2). macOS: NSView subclass whose
// first ivar is _scrollView (Preview reads it through _OBJC_IVAR_$_IKImageView2._scrollView); the ivar names and
// order below are from a probe on the Mac VM. Reef's version draws the image fitted in the view (zoom to fit) with no
// zoom, rotation or Live Text yet.
#import <AppKit/AppKit.h>
#import <ImageIO/ImageIO.h>
#import <objc/runtime.h>

NSString *const kIKGeometryChanged = @"kIKGeometryChanged";
NSString *const kIKInitialCenter = @"kIKInitialCenter";
NSString *const kIKInitialZoomFactor = @"kIKInitialZoomFactor";
NSString *const kIKKeepZoomToFitSticky = @"kIKKeepZoomToFitSticky";
NSString *const kIKZoomToFitOnStart = @"kIKZoomToFitOnStart";
NSString *const IKImageCompletedInitialLoadingNotification = @"IKImageCompletedInitialLoadingNotification";

@interface IKImageView2 : NSView {
    NSScrollView *_scrollView;
    BOOL _alwaysHidesScrollers;
    BOOL _restrainsMinZoomToViewSize;
    BOOL _hasImage;
    id _documentViewInLoading;
    CGImageRef _reefImage;
    NSDictionary *_reefProperties;
    id _delegate;
}
@end

@implementation IKImageView2

- (BOOL)isFlipped { return NO; }
- (id)delegate { return _delegate; }
- (void)setDelegate:(id)delegate { _delegate = delegate; }
- (BOOL)hasImage { return _hasImage; }
- (CGImageRef)image { return _reefImage; }
- (NSDictionary *)imageProperties { return _reefProperties; }

- (void)setImage:(CGImageRef)image imageProperties:(NSDictionary *)properties
{
    if (image) CGImageRetain(image);
    if (_reefImage) CGImageRelease(_reefImage);
    _reefImage = image;
    _reefProperties = [properties copy];
    _hasImage = image != NULL;
    [self setNeedsDisplay:YES];
    [[NSNotificationCenter defaultCenter] postNotificationName:IKImageCompletedInitialLoadingNotification object:self];
}

- (void)setImage:(CGImageRef)image imageProperties:(NSDictionary *)properties options:(NSDictionary *)options
{
    [self setImage:image imageProperties:properties];
}

- (void)setImageWithURL:(NSURL *)url
{
    CGImageSourceRef source = url ? CGImageSourceCreateWithURL((__bridge CFURLRef)url, NULL) : NULL;
    CGImageRef image = source ? CGImageSourceCreateImageAtIndex(source, 0, NULL) : NULL;
    NSDictionary *properties = source ? (__bridge_transfer NSDictionary *)CGImageSourceCopyPropertiesAtIndex(source, 0, NULL) : nil;
    [self setImage:image imageProperties:properties];
    if (image) CGImageRelease(image);
    if (source) CFRelease(source);
}


- (NSScrollView *)scrollView { return _scrollView; }
- (CGFloat)zoomFactor { return 1; }
- (NSSize)imageSize { return _reefImage ? NSMakeSize(CGImageGetWidth(_reefImage), CGImageGetHeight(_reefImage)) : NSZeroSize; }
- (void)setImage:(CGImageRef)image imageProperties:(NSDictionary *)properties displayProperties:(NSDictionary *)display
{
    [self setImage:image imageProperties:properties];
}
- (void)setImageURL:(NSURL *)url withDisplayProperties:(NSDictionary *)display { [self setImageWithURL:url]; }
- (void)setImageURL:(NSURL *)url imageAtIndex:(NSUInteger)index withDisplayProperties:(NSDictionary *)display { [self setImageWithURL:url]; }
- (void)setImageData:(NSData *)data withDisplayProperties:(NSDictionary *)display
{
    [self setImageData:data imageAtIndex:0 withDisplayProperties:display];
}
- (void)setImageData:(NSData *)data imageAtIndex:(NSUInteger)index withDisplayProperties:(NSDictionary *)display
{
    CGImageSourceRef source = data ? CGImageSourceCreateWithData((__bridge CFDataRef)data, NULL) : NULL;
    CGImageRef image = source ? CGImageSourceCreateImageAtIndex(source, index, NULL) : NULL;
    NSDictionary *properties = source ? (__bridge_transfer NSDictionary *)CGImageSourceCopyPropertiesAtIndex(source, index, NULL) : nil;
    [self setImage:image imageProperties:properties];
    if (image) CGImageRelease(image);
    if (source) CFRelease(source);
}

- (void)drawRect:(NSRect)dirty
{
    [[NSColor colorWithCalibratedWhite:0.93 alpha:1] setFill];
    NSRectFill(dirty);
    if (!_reefImage)
        return;
    NSRect bounds = self.bounds;
    CGFloat w = CGImageGetWidth(_reefImage), h = CGImageGetHeight(_reefImage);
    CGFloat scale = MIN(bounds.size.width / w, bounds.size.height / h);
    if (scale > 1) scale = 1;
    CGRect r = CGRectMake(NSMidX(bounds) - w * scale / 2, NSMidY(bounds) - h * scale / 2, w * scale, h * scale);
    CGContextRef cg = [[NSGraphicsContext currentContext] CGContext];
    CGContextSetInterpolationQuality(cg, kCGInterpolationHigh);
    CGContextDrawImage(cg, r, _reefImage);
}

- (void)dealloc
{
    if (_reefImage) CGImageRelease(_reefImage);
}

@end

// The rest of IKImageView2's public-facing methods (names from the macOS 26 class, Mac VM probe) answer zero / do
// nothing until Reef implements zoom, rotation, HDR and Live Text: added on first use.
static const char *const reefIKImageView2Methods[] = {
    "dealloc",
    "delegate",
    "setDelegate:",
    "backgroundColor",
    "applicationShouldSuppressHDRContent",
    "awakeFromNib",
    "contentsEDRStrength",
    "contentsMaximumDesiredEDR",
    "copy:",
    "imageRect",
    "imageSize",
    "initWithFrame:",
    "magnificationInflectionPointsForScrollView:",
    "magnifyWithEvent:",
    "menuDidClose:",
    "mouseDown:",
    "scrollView",
    "setAnimates:",
    "setBackgroundColor:",
    "setWantsExtendedDynamicRangeContent:",
    "viewDidMoveToWindow",
    "wantsExtendedDynamicRangeContent",
    "commonInit",
    "rotationAngle",
    "setRotationAngle:",
    "contentOverlayView",
    "visualSearchInfoButtonGlyphName",
    "annotationsView",
    "imageRectInView",
    "stickyZoomToFit",
    "convertPointFromImage:",
    "convertPointToImage:",
    "convertRectFromImage:",
    "convertRectToImage:",
    "copyText:",
    "forceReanalysisWithFlattenedImageData:",
    "hasActiveTextSelection",
    "hasResultsForAnalysisTypes:",
    "maxZoomFactor",
    "minZoomFactor",
    "removeCurrentAnalysis",
    "resetTextSelection",
    "restrainsMinZoomToViewSize",
    "rotateImageLeft:",
    "rotateImageRight:",
    "setAnalysisContentsRect:",
    "setAutomaticallyShowVisualSearchResults:",
    "setCopySubjectEnabled:",
    "setImage:imageProperties:displayProperties:",
    "setImageData:imageAtIndex:withDisplayProperties:",
    "setImageURL:imageAtIndex:withDisplayProperties:",
    "setInhibitAutomaticReanalysis:",
    "setLoadsSynchronously:",
    "setMaxZoomFactor:",
    "setMinZoomFactor:",
    "setQuickActionsEnabled:",
    "setRestrainsMinZoomToViewSize:",
    "setVisionKitDelegate:",
    "setVisionKitInteractionTypes:",
    "setZoomFactor:withCenter:animate:stickyFit:",
    "updateUnderlyingCIImage:imageProperties:displayProperties:usingFlattenedImage:",
    "visionKitDelegate",
    "visionKitInteractionTypes",
    "visualSearchFilledInfoButtonGlyphName",
    "zoomFactor",
    "setZoomFactor:",
    "clipviewBoundsChanged:",
    "setAlwaysHidesScrollers:",
    "setShouldUseTiles:",
    "setZoomFactor:centeredAtImagePoint:animate:stickyFit:",
    "softProofFilter",
    "HDRUpdatesPaused",
    "setShowsCheckerboardBackground:",
    "updateHDRFocus:",
    "alwaysHidesScrollers",
    "analysisContentsRect",
    "animateEDRToMatchViewSize:duration:",
    "annotationsLayer",
    "applyFiltersToImage:",
    "applyFlipAnimation:",
    "applyZoomAnimationFrom:to:",
    "automaticallyShowVisualSearchResults",
    "beginImageSubjectAnalysisIfNecessary",
    "borrowContent",
    "cancelAndDisposeOfDocumentViewInLoading",
    "contentRoundsCorners",
    "contentViewReadyForDisplay:",
    "copySubject:",
    "copySubjectEnabled",
    "dataDetectorExistsAtPoint:",
    "defaultTransformAnimationDuration",
    "didCompleteFlipAnimation",
    "didCompleteRotationAnimation",
    "didCompleteZoomAnimation",
    "flattenedUnfilteredCIImage",
    "flipImageHorizontal:",
    "flipImageVertical:",
    "forceReanalysisWithFlattenedImageAtURL:",
    "freezeMoveToWindowUpdates",
    "hdrFocusMode",
    "hdrSuppressionLock",
    "highlightedString",
    "ik_didRotate",
    "ik_setRotationAngleCenteredInSafeArea:",
    "ik_setRotationAngleWithAnimation:duration:",
    "ik_willRotateAnimated:setupCompletion:",
    "imageAnalysisManagerAllowsCopyAndSharing:",
    "imageContentView",
    "imageHasHDR",
    "inhibitAutomaticReanalysis",
    "isAnimatingTransform",
    "isSubjectHighlightAvailable",
    "layeredImageDocumentView",
    "loadingFailed",
    "loadsSynchronously",
    "magnificationInflectionPoints",
    "newVisibleImageSnapshot",
    "originalImageFileWillChangeOnDiskTo:",
    "quickActionsEnabled",
    "redrawTiles",
    "redrawVisibleRect",
    "reenableEDRUpdateWithAnimationDuration:",
    "reloadWithHDR:completion:",
    "returnBorrowedContent",
    "scrollviewFrameChanged:",
    "selectAllText:",
    "setAllowsGestureElasticity:",
    "setApplicationShouldSuppressHDRContent:",
    "setCIImage:imageProperties:displayProperties:",
    "setCIImage:imageProperties:displayProperties:colorSpace:",
    "setContentRoundsCorners:",
    "setHDRUpdatesPaused:",
    "setHdrFocusMode:",
    "setHdrSuppressionLock:",
    "setHighlightedString:",
    "setImageData:withDisplayProperties:",
    "setImageURL:withDisplayProperties:",
    "setMinNearestNeighborScale:",
    "setSoftProofFilter:",
    "setStickyZoomToFit:",
    "setSubjectHighlightActive:",
    "setupForZoomAnimationCenteredAroundImagePoint:",
    "shouldUseTiles",
    "showsCheckerboardBackground",
    "subjectAnalysisAvailabilityDidUpdateForContentView:",
    "subjectHighlightActive",
    "textExistsAtPoint:",
    "unfreezeMoveToWindowUpdates",
    "updateHDRFocusWithAnimation:",
    "updateUnderlyingCIImage:imageProperties:displayProperties:usingFlattenedImage:colorSpace:",
    "updatedDisplayPropertiesFromScreen:",
    "visualSearchExistsAtPoint:",
    "willCompleteFlipAnimation",
    "willCompleteRotationAnimation",
    "willCompleteZoomAnimation",
    "zoomImageToScale:aroundImagePoint:",
    "zoomToFitScaleFactor",
    "zoomToFitSticky:",
    "zoomToFullSize",
};

static id reefIKZero(id self, SEL _cmd, ...) { return nil; }

@implementation IKImageView2 (ReefFallback)
+ (BOOL)resolveInstanceMethod:(SEL)sel
{
    const char *name = sel_getName(sel);
    for (size_t i = 0; i < sizeof reefIKImageView2Methods / sizeof *reefIKImageView2Methods; i++) {
        if (strcmp(name, reefIKImageView2Methods[i]) == 0) {
            class_addMethod(self, sel, (IMP)reefIKZero, "@@:");
            return YES;
        }
    }
    return [super resolveInstanceMethod:sel];
}
@end
