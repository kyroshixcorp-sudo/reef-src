// SPDX-FileCopyrightText: 2026 Alexandru Balan
// SPDX-License-Identifier: BSD-2-Clause
//
// ImageKit (Quartz.framework/Frameworks/ImageKit): the image browser and the slideshow, as far as apps subclass and call
// them (Photo Booth's photo tray is an IKImageBrowserView with its own cells). Class hierarchy, constant values and
// the methods apps use were read on the Mac VM (macOS 26) with the Objective-C runtime; the drawing is our own: a grid
// of cells, the cell's layers (layerForType:) when it gives them, else the item's image fitted into the cell.

#import <AppKit/AppKit.h>
#import <QuartzCore/QuartzCore.h>

NSString *const IKImageBrowserPathRepresentationType = @"IKImageBrowserPathRepresentationType";
NSString *const IKImageBrowserNSURLRepresentationType = @"IKImageBrowserNSURLRepresentationType";
NSString *const IKImageBrowserNSImageRepresentationType = @"IKImageBrowserNSImageRepresentationType";
NSString *const IKImageBrowserCGImageRepresentationType = @"IKImageBrowserCGImageRepresentationType";
NSString *const IKImageBrowserCGImageSourceRepresentationType = @"IKImageBrowserCGImageSourceRepresentationType";
NSString *const IKImageBrowserNSDataRepresentationType = @"IKImageBrowserNSDataRepresentationType";
NSString *const IKImageBrowserNSBitmapImageRepresentationType = @"IKImageBrowserNSBitmapImageRepresentationType";
NSString *const IKImageBrowserBackgroundColorKey = @"IKImageBrowserBackgroundColorKey";
NSString *const IKImageBrowserSelectionColorKey = @"IKImageBrowserSelectionColorKey";
NSString *const IKImageBrowserCellsOutlineColorKey = @"IKImageBrowserCellsOutlineColorKey";
NSString *const IKImageBrowserCellsTitleAttributesKey = @"IKImageBrowserCellsTitleAttributesKey";
NSString *const IKImageBrowserCellsHighlightedTitleAttributesKey = @"IKImageBrowserCellsHighlightedTitleAttributesKey";
NSString *const IKImageBrowserCellsSubtitleAttributesKey = @"IKImageBrowserCellsSubtitleAttributesKey";
NSString *const IKImageBrowserCellBackgroundLayer = @"IKImageBrowserCellBackgroundLayer";
NSString *const IKImageBrowserCellForegroundLayer = @"IKImageBrowserCellForegroundLayer";
NSString *const IKImageBrowserCellSelectionLayer = @"IKImageBrowserCellSelectionLayer";
NSString *const IKImageBrowserCellPlaceHolderLayer = @"IKImageBrowserCellPlaceHolderLayer";
NSString *const IKSlideshowModeImages = @"IKSlideshowModeImages";
NSString *const IKSlideshowModePDF = @"IKSlideshowModePDF";
NSString *const IKSlideshowModeOther = @"IKSlideshowModeOther";
NSString *const IKSlideshowWrapAround = @"IKSlideshowWrapAround";
NSString *const IKSlideshowStartPaused = @"IKSlideshowStartPaused";
NSString *const IKSlideshowStartIndex = @"IKSlideshowStartIndex";
NSString *const IKSlideshowScreen = @"IKSlideshowScreen";
NSString *const IKSlideshowAudioFile = @"IKSlideshowAudioFile";
NSString *const IKSlideshowPDFDisplayBox = @"IKSlideshowPDFDisplayBox";
NSString *const IKSlideshowPDFDisplayMode = @"IKSlideshowPDFDisplayMode";
NSString *const IKSlideshowPDFDisplaysAsBook = @"IKSlideshowPDFDisplaysAsBook";

@class IKImageBrowserView;

// The informal protocols of the data source, the delegate and the items (IKImageBrowserView.h).
@interface NSObject (IKImageBrowserInformal)
- (NSUInteger)numberOfItemsInImageBrowser:(IKImageBrowserView *)browser;
- (id)imageBrowser:(IKImageBrowserView *)browser itemAtIndex:(NSUInteger)index;
- (void)imageBrowser:(IKImageBrowserView *)browser removeItemsAtIndexes:(NSIndexSet *)indexes;
- (void)imageBrowserSelectionDidChange:(IKImageBrowserView *)browser;
- (void)imageBrowser:(IKImageBrowserView *)browser cellWasDoubleClickedAtIndex:(NSUInteger)index;
- (void)imageBrowser:(IKImageBrowserView *)browser cellWasRightClickedAtIndex:(NSUInteger)index withEvent:(NSEvent *)event;
- (void)imageBrowser:(IKImageBrowserView *)browser backgroundWasRightClickedWithEvent:(NSEvent *)event;
- (NSString *)imageRepresentationType;
- (id)imageRepresentation;
- (void)slideshowDidStop;
@end

@interface IKImageBrowserCell : NSObject {
@public
    __weak IKImageBrowserView *_view;
    id _item;
    NSUInteger _index;
    NSRect _frame;
    BOOL _hidden;
}
@end

@interface IKImageBrowserView : NSView {
@public
    __weak id _dataSource;
    __weak id _delegate;
    NSSize _cellSize, _intercellSpacing;
    NSIndexSet *_selection;
    NSColor *_background;
    Class _cellClass;
    NSMutableArray<IKImageBrowserCell *> *_cells;
    NSUInteger _styleMask, _contentResizingMask;
    unsigned _animationsMask;
    BOOL _allowsEmptySelection, _allowsMultipleSelection, _allowsReordering, _animates, _canControlQuickLookPanel;
    float _zoom;
    id _context;
}
- (NSUInteger)numberOfItems;
- (NSRect)itemFrameAtIndex:(NSInteger)index;
- (NSIndexSet *)selectionIndexes;
@end

#pragma mark - cell

@implementation IKImageBrowserCell
- (IKImageBrowserView *)imageBrowserView { return _view; }
- (IKImageBrowserView *)browser { return _view; }
- (id)representedItem { return _item; }
- (NSUInteger)indexOfRepresentedItem { return _index; }
- (NSRect)frame { return _frame; }
- (void)setFrame:(NSRect)frame { _frame = frame; }
- (NSPoint)position { return _frame.origin; }
- (void)setPosition:(NSPoint)p { _frame.origin = p; }
- (BOOL)hidden { return _hidden; }
- (void)setHidden:(BOOL)h { _hidden = h; }
- (BOOL)isSelected { return [_view.selectionIndexes containsIndex:_index]; }
- (NSUInteger)cellState { return 2; } // IKImageStateReady
- (CGFloat)opacity { return 1; }
- (NSImageAlignment)imageAlignment { return NSImageAlignCenter; }
- (unsigned long long)fileSize { return 0; }
- (void)invalidate { [_view setNeedsDisplayInRect:_frame]; }
- (NSRect)imageContainerFrame { return NSInsetRect(_frame, 4, 4); }
- (NSRect)roundedFrame { return [self imageFrame]; }
// The image fitted into the container, keeping its proportions.
- (NSRect)imageFrame
{
    NSRect box = [self imageContainerFrame];
    NSSize size = [self imageSize];
    if (size.width <= 0 || size.height <= 0)
        return box;
    CGFloat scale = MIN(box.size.width / size.width, box.size.height / size.height);
    NSSize s = NSMakeSize(size.width * scale, size.height * scale);
    return NSMakeRect(NSMidX(box) - s.width / 2, NSMidY(box) - s.height / 2, s.width, s.height);
}
- (NSRect)selectionFrame { return NSInsetRect([self imageFrame], -3, -3); }
- (NSRect)titleFrame { return NSMakeRect(_frame.origin.x, _frame.origin.y - 16, _frame.size.width, 16); }
- (NSRect)subtitleFrame { return NSMakeRect(_frame.origin.x, _frame.origin.y - 32, _frame.size.width, 16); }
- (CALayer *)layerForType:(NSString *)type { return nil; }
- (void)drawPlaceHolder {}
- (void)drawSelection {}
- (void)drawOverlays {}

// The item's picture as an NSImage, whatever representation it gives.
- (NSImage *)image
{
    id item = _item;
    if (![item respondsToSelector:@selector(imageRepresentation)])
        return nil;
    id rep = [item imageRepresentation];
    NSString *type = [item respondsToSelector:@selector(imageRepresentationType)] ? [item imageRepresentationType] : nil;
    if (!rep)
        return nil;
    if ([rep isKindOfClass:[NSImage class]])
        return rep;
    if ([type isEqualToString:IKImageBrowserCGImageRepresentationType] || CFGetTypeID((__bridge CFTypeRef)rep) == CGImageGetTypeID())
        return [[NSImage alloc] initWithCGImage:(__bridge CGImageRef)rep size:NSZeroSize];
    if ([rep isKindOfClass:[NSURL class]])
        return [[NSImage alloc] initWithContentsOfURL:rep];
    if ([rep isKindOfClass:[NSString class]])
        return [[NSImage alloc] initWithContentsOfFile:rep];
    if ([rep isKindOfClass:[NSData class]])
        return [[NSImage alloc] initWithData:rep];
    if ([rep isKindOfClass:[NSImageRep class]]) {
        NSImage *image = [[NSImage alloc] initWithSize:[rep size]];
        [image addRepresentation:rep];
        return image;
    }
    return nil;
}
- (NSSize)imageSize { return [self image].size; }

- (void)drawLayer:(NSString *)type inContext:(CGContextRef)cg
{
    CALayer *layer = [self layerForType:type];
    if (!layer)
        return;
    CGContextSaveGState(cg);
    CGContextTranslateCTM(cg, _frame.origin.x, _frame.origin.y);
    [layer renderInContext:cg];
    CGContextRestoreGState(cg);
}

- (void)drawInView
{
    CGContextRef cg = NSGraphicsContext.currentContext.CGContext;
    [self drawLayer:IKImageBrowserCellBackgroundLayer inContext:cg];
    BOOL selected = [self isSelected];
    if (selected && ![self layerForType:IKImageBrowserCellSelectionLayer]) {
        NSColor *color = [_view valueForKey:IKImageBrowserSelectionColorKey] ?: NSColor.selectedContentBackgroundColor;
        [color setFill];
        [[NSBezierPath bezierPathWithRoundedRect:[self selectionFrame] xRadius:4 yRadius:4] fill];
    }
    if (selected)
        [self drawLayer:IKImageBrowserCellSelectionLayer inContext:cg];
    NSImage *image = [self image];
    if (image)
        [image drawInRect:[self imageFrame] fromRect:NSZeroRect operation:NSCompositingOperationSourceOver fraction:[self opacity]
            respectFlipped:YES hints:nil];
    else
        [self drawLayer:IKImageBrowserCellPlaceHolderLayer inContext:cg];
    [self drawLayer:IKImageBrowserCellForegroundLayer inContext:cg];
}
@end

#pragma mark - browser view

@implementation IKImageBrowserView

- (void)setUp
{
    _cellSize = NSMakeSize(100, 100);
    _intercellSpacing = NSMakeSize(10, 10);
    _selection = [NSIndexSet indexSet];
    _cells = [NSMutableArray array];
    _cellClass = [IKImageBrowserCell class];
    _allowsEmptySelection = YES;
    _allowsMultipleSelection = YES;
    _animates = YES;
    _zoom = 0.5;
}
- (instancetype)initWithFrame:(NSRect)frame
{
    if ((self = [super initWithFrame:frame]))
        [self setUp];
    return self;
}
- (instancetype)initWithCoder:(NSCoder *)coder
{
    if ((self = [super initWithCoder:coder]))
        [self setUp];
    return self;
}

- (BOOL)isFlipped { return YES; }
- (BOOL)isOpaque { return _background != nil; }
- (BOOL)acceptsFirstResponder { return YES; }

- (id)dataSource { return _dataSource; }
- (void)setDataSource:(id)source { _dataSource = source; [self reloadData]; }
- (id)delegate { return _delegate; }
- (void)setDelegate:(id)delegate { _delegate = delegate; }
- (NSSize)cellSize { return _cellSize; }
- (void)setCellSize:(NSSize)size { _cellSize = size; [self setNeedsDisplay:YES]; }
- (NSSize)intercellSpacing { return _intercellSpacing; }
- (void)setIntercellSpacing:(NSSize)size { _intercellSpacing = size; [self setNeedsDisplay:YES]; }
- (float)zoomValue { return _zoom; }
- (void)setZoomValue:(float)z { _zoom = z; [self setNeedsDisplay:YES]; }
- (NSUInteger)cellsStyleMask { return _styleMask; }
- (void)setCellsStyleMask:(NSUInteger)mask { _styleMask = mask; }
- (NSUInteger)contentResizingMask { return _contentResizingMask; }
- (void)setContentResizingMask:(NSUInteger)mask { _contentResizingMask = mask; }
- (unsigned)animationsMask { return _animationsMask; }
- (void)setAnimationsMask:(unsigned)mask { _animationsMask = mask; }
- (BOOL)animates { return _animates; }
- (void)setAnimates:(BOOL)b { _animates = b; }
- (BOOL)isAnimating { return NO; }
- (BOOL)allowsEmptySelection { return _allowsEmptySelection; }
- (void)setAllowsEmptySelection:(BOOL)b { _allowsEmptySelection = b; }
- (BOOL)allowsMultipleSelection { return _allowsMultipleSelection; }
- (void)setAllowsMultipleSelection:(BOOL)b { _allowsMultipleSelection = b; }
- (BOOL)allowsReordering { return _allowsReordering; }
- (void)setAllowsReordering:(BOOL)b { _allowsReordering = b; }
- (BOOL)canControlQuickLookPanel { return _canControlQuickLookPanel; }
- (void)setCanControlQuickLookPanel:(BOOL)b { _canControlQuickLookPanel = b; }
- (void)setDirectImportMode:(BOOL)b {}
- (void)setEnablePrefetch:(BOOL)b {}
- (void)setPixelFormat:(id)format {}
- (id)openGLContext { return nil; }
- (id)imageBrowserContext { return _context; }
- (void)setImageBrowserContext:(id)context { _context = context; }
- (id)layoutManager { return nil; }
- (id)renderer { return nil; }
- (void)setCellClass:(Class)cls { _cellClass = cls ?: [IKImageBrowserCell class]; [_cells removeAllObjects]; [self setNeedsDisplay:YES]; }
- (void)setBackgroundColor:(NSColor *)color { _background = color; [self setNeedsDisplay:YES]; }
- (NSColor *)backgroundColor { return _background; }
- (void)setBackgroundLayer:(CALayer *)layer {}
- (void)setForegroundLayer:(CALayer *)layer {}
- (CALayer *)backgroundLayer { return nil; }
- (CALayer *)foregroundLayer { return nil; }

- (NSUInteger)numberOfItems
{
    id source = _dataSource;
    return [source respondsToSelector:@selector(numberOfItemsInImageBrowser:)] ? [source numberOfItemsInImageBrowser:self] : 0;
}
- (NSUInteger)numberOfColumns
{
    CGFloat step = _cellSize.width + _intercellSpacing.width;
    return MAX(1, (NSUInteger)floor((NSWidth(self.bounds) - _intercellSpacing.width) / step));
}
- (NSUInteger)numberOfRows
{
    NSUInteger columns = [self numberOfColumns], n = [self numberOfItems];
    return (n + columns - 1) / columns;
}
- (NSRect)itemFrameAtIndex:(NSInteger)index
{
    NSUInteger columns = [self numberOfColumns];
    NSUInteger row = index / columns, column = index % columns;
    return NSMakeRect(_intercellSpacing.width + column * (_cellSize.width + _intercellSpacing.width),
                      _intercellSpacing.height + row * (_cellSize.height + _intercellSpacing.height), _cellSize.width, _cellSize.height);
}
- (NSRect)cellFrameAtIndex:(NSUInteger)index { return [self itemFrameAtIndex:index]; }
- (NSRange)rowIndexesInRect:(NSRect)rect { return NSMakeRange(0, [self numberOfRows]); }
- (NSIndexSet *)visibleItemIndexes { return [NSIndexSet indexSetWithIndexesInRange:NSMakeRange(0, [self numberOfItems])]; }
- (NSInteger)indexOfItemAtPoint:(NSPoint)point
{
    NSUInteger n = [self numberOfItems];
    for (NSUInteger i = 0; i < n; i++)
        if (NSPointInRect(point, [self itemFrameAtIndex:i]))
            return i;
    return NSNotFound;
}

- (IKImageBrowserCell *)newCellForRepresentedItem:(id)item
{
    IKImageBrowserCell *cell = [_cellClass new];
    cell->_view = self;
    cell->_item = item;
    return cell;
}
- (IKImageBrowserCell *)cellForItemAtIndex:(NSUInteger)index
{
    id source = _dataSource;
    if (index >= [self numberOfItems] || ![source respondsToSelector:@selector(imageBrowser:itemAtIndex:)])
        return nil;
    id item = [source imageBrowser:self itemAtIndex:index];
    while (_cells.count <= index)
        [_cells addObject:(IKImageBrowserCell *)[NSNull null]];
    IKImageBrowserCell *cell = _cells[index];
    if ((id)cell == [NSNull null] || cell->_item != item) {
        cell = [self newCellForRepresentedItem:item];
        _cells[index] = cell;
    }
    cell->_index = index;
    cell->_frame = [self itemFrameAtIndex:index];
    return cell;
}
- (NSArray *)cells
{
    NSMutableArray *cells = [NSMutableArray array];
    NSUInteger n = [self numberOfItems];
    for (NSUInteger i = 0; i < n; i++) {
        IKImageBrowserCell *cell = [self cellForItemAtIndex:i];
        if (cell)
            [cells addObject:cell];
    }
    return cells;
}

- (void)reloadData
{
    [_cells removeAllObjects];
    NSUInteger n = [self numberOfItems];
    NSMutableIndexSet *kept = [NSMutableIndexSet indexSet];
    [_selection enumerateIndexesUsingBlock:^(NSUInteger i, BOOL *stop) {
        if (i < n)
            [kept addIndex:i];
    }];
    _selection = kept;
    [self setNeedsDisplay:YES];
}
- (void)reloadCellDataAtIndex:(NSUInteger)index
{
    if (index < _cells.count)
        _cells[index] = (IKImageBrowserCell *)[NSNull null];
    [self setNeedsDisplayInRect:[self itemFrameAtIndex:index]];
}

- (NSIndexSet *)selectionIndexes { return _selection; }
- (void)setSelectionIndexes:(NSIndexSet *)indexes byExtendingSelection:(BOOL)extend
{
    NSMutableIndexSet *s = extend ? [_selection mutableCopy] : [NSMutableIndexSet indexSet];
    [s addIndexes:indexes ?: [NSIndexSet indexSet]];
    if ([s isEqualToIndexSet:_selection])
        return;
    _selection = s;
    [self setNeedsDisplay:YES];
    id delegate = _delegate;
    if ([delegate respondsToSelector:@selector(imageBrowserSelectionDidChange:)])
        [delegate imageBrowserSelectionDidChange:self];
}
- (void)selectAllItems { [self setSelectionIndexes:[NSIndexSet indexSetWithIndexesInRange:NSMakeRange(0, [self numberOfItems])] byExtendingSelection:NO]; }
- (void)selectAll:(id)sender { [self selectAllItems]; }
- (void)deleteSelection
{
    id source = _dataSource;
    if ([source respondsToSelector:@selector(imageBrowser:removeItemsAtIndexes:)] && _selection.count) {
        [source imageBrowser:self removeItemsAtIndexes:_selection];
        [self reloadData];
    }
}
- (void)scrollIndexToVisible:(NSInteger)index { [self scrollRectToVisible:[self itemFrameAtIndex:index]]; }
- (void)collapseGroupAtIndex:(NSUInteger)index {}
- (void)expandGroupAtIndex:(NSUInteger)index {}
- (BOOL)isGroupExpandedAtIndex:(NSUInteger)index { return YES; }

- (void)drawRect:(NSRect)dirty
{
    if (_background) {
        [_background setFill];
        NSRectFill(dirty);
    }
    NSUInteger n = [self numberOfItems];
    for (NSUInteger i = 0; i < n; i++) {
        if (!NSIntersectsRect([self itemFrameAtIndex:i], dirty))
            continue;
        IKImageBrowserCell *cell = [self cellForItemAtIndex:i];
        if (cell && !cell->_hidden)
            [cell drawInView];
    }
}

- (void)mouseDown:(NSEvent *)event
{
    [self.window makeFirstResponder:self];
    NSPoint p = [self convertPoint:event.locationInWindow fromView:nil];
    NSInteger index = [self indexOfItemAtPoint:p];
    id delegate = _delegate;
    if (index == NSNotFound) {
        if (_allowsEmptySelection)
            [self setSelectionIndexes:[NSIndexSet indexSet] byExtendingSelection:NO];
        if ([delegate respondsToSelector:@selector(imageBrowser:backgroundWasRightClickedWithEvent:)] && (event.modifierFlags & NSEventModifierFlagControl))
            [delegate imageBrowser:self backgroundWasRightClickedWithEvent:event];
        return;
    }
    BOOL extend = _allowsMultipleSelection && (event.modifierFlags & (NSEventModifierFlagCommand | NSEventModifierFlagShift));
    [self setSelectionIndexes:[NSIndexSet indexSetWithIndex:index] byExtendingSelection:extend];
    if (event.clickCount == 2 && [delegate respondsToSelector:@selector(imageBrowser:cellWasDoubleClickedAtIndex:)])
        [delegate imageBrowser:self cellWasDoubleClickedAtIndex:index];
}
- (void)rightMouseDown:(NSEvent *)event
{
    NSPoint p = [self convertPoint:event.locationInWindow fromView:nil];
    NSInteger index = [self indexOfItemAtPoint:p];
    id delegate = _delegate;
    if (index != NSNotFound && [delegate respondsToSelector:@selector(imageBrowser:cellWasRightClickedAtIndex:withEvent:)])
        [delegate imageBrowser:self cellWasRightClickedAtIndex:index withEvent:event];
    else if (index == NSNotFound && [delegate respondsToSelector:@selector(imageBrowser:backgroundWasRightClickedWithEvent:)])
        [delegate imageBrowser:self backgroundWasRightClickedWithEvent:event];
}
- (void)keyDown:(NSEvent *)event
{
    unichar c = event.charactersIgnoringModifiers.length ? [event.charactersIgnoringModifiers characterAtIndex:0] : 0;
    if (c == NSDeleteCharacter || c == NSDeleteFunctionKey)
        [self deleteSelection];
    else
        [super keyDown:event];
}
@end

#pragma mark - offscreen renderer, slideshow

@interface IKImageBrowserCellOffscreenRenderer : NSObject
@end
@implementation IKImageBrowserCellOffscreenRenderer {
    CGContextRef _cg;
    NSUInteger _styleMask;
    id _context;
}
+ (instancetype)rendererWithCGContext:(CGContextRef)cg
{
    IKImageBrowserCellOffscreenRenderer *r = [self new];
    r->_cg = cg ? CGContextRetain(cg) : NULL;
    return r;
}
- (void)dealloc
{
    if (_cg)
        CGContextRelease(_cg);
}
- (CGContextRef)context { return _cg; }
- (NSRect)bounds { return _cg ? NSMakeRect(0, 0, CGBitmapContextGetWidth(_cg), CGBitmapContextGetHeight(_cg)) : NSZeroRect; }
- (NSArray *)cells { return @[]; }
- (NSIndexSet *)selectionIndexes { return [NSIndexSet indexSet]; }
- (NSUInteger)cellsStyleMask { return _styleMask; }
- (void)setCellsStyleMask:(NSUInteger)mask { _styleMask = mask; }
- (id)imageBrowserContext { return _context; }
- (void)setImageBrowserContext:(id)c { _context = c; }
- (id)layoutManager { return nil; }
- (id)renderer { return self; }
- (id)delegate { return nil; }
- (BOOL)isAnimating { return NO; }
// Draws the cell into the renderer's bitmap context.
- (void)renderCell:(IKImageBrowserCell *)cell components:(int)components
{
    if (!_cg || !cell)
        return;
    NSGraphicsContext *saved = NSGraphicsContext.currentContext;
    NSGraphicsContext.currentContext = [NSGraphicsContext graphicsContextWithCGContext:_cg flipped:NO];
    [cell drawInView];
    NSGraphicsContext.currentContext = saved;
}
@end

// The slideshow: Reef has no full screen slideshow window yet; a run is accepted and ends at once.
@interface IKSlideshow : NSObject
@property NSTimeInterval autoPlayDelay;
@end
@implementation IKSlideshow
+ (IKSlideshow *)sharedSlideshow
{
    static IKSlideshow *shared;
    static dispatch_once_t once;
    dispatch_once(&once, ^{ shared = [IKSlideshow new]; });
    return shared;
}
+ (BOOL)canExportToApplication:(NSString *)identifier { return NO; }
+ (void)exportSlideshowItem:(id)item toApplication:(NSString *)identifier {}
- (instancetype)init
{
    if ((self = [super init]))
        _autoPlayDelay = 2;
    return self;
}
- (void)runSlideshowWithDataSource:(id)source inMode:(NSString *)mode options:(NSDictionary *)options
{
    if ([source respondsToSelector:@selector(slideshowDidStop)])
        [source slideshowDidStop];
}
- (void)stopSlideshow:(id)sender {}
- (void)reloadData {}
- (void)reloadSlideshowItemAtIndex:(NSUInteger)index {}
- (NSUInteger)indexOfCurrentSlideshowItem { return 0; }
@end
