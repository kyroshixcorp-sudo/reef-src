// SPDX-FileCopyrightText: 2026 Alexandru Balan
// SPDX-License-Identifier: BSD-2-Clause

// The Objective-C DOM of the legacy WebView (WebKit.framework DOM*.h: DOMDocument, DOMNode, DOMElement, DOMCSSStyleDeclaration,
// DOMRange ...) and the frame view (WebFrameView, its scroll view and document view). Reef's WebView draws the page in
// another process and has no DOM objects in this one, only synchronous script evaluation
// (-stringByEvaluatingJavaScriptFromString:). Each DOM object here stands for a page object kept in a table of the page
// (window.__reefDOM); a message is sent on as the same DOM call in the page, with the arguments and the result converted:
// strings and numbers as values, page objects as DOM objects (one per page object, so identity holds). The names follow
// the DOM bindings: a getter is the attribute or a method without arguments, setFoo: assigns foo unless the object has a
// setFoo method, and a method with arguments is named by its first keyword (setAttribute:value: is setAttribute).
// Event listeners: the page queues the events, which are handed to -handleEvent: from the main run loop.
// Apps that use it: Tumult Hype 4 (its scene editor builds and edits the scene through these objects).

#import <AppKit/AppKit.h>
#import <objc/runtime.h>
#import <objc/message.h>

@interface WebView : NSView
- (NSString *)stringByEvaluatingJavaScriptFromString:(NSString *)script;
- (id)mainFrame;
@end

@interface WebView (ReefBackground)
- (BOOL)drawsBackground;
@end

@interface NSObject (ReefWebFrame)
- (WebView *)webView;
@end

static BOOL logDOM;

// The page side: a table of objects, the event queue, and the conversion of results.
static NSString *const PageSupport =
    @"(function(){if(window.__reefDOM&&window.__reefDOM.d===document)return;"
     "var r={d:document,o:[document],m:new Map(),q:[],l:[]};r.m.set(document,0);"
     "r.put=function(x){if(x===null||x===undefined)return null;var t=typeof x;"
     "if(t==='string')return{t:'s',v:x};if(t==='number')return{t:'n',v:x};if(t==='boolean')return{t:'b',v:x};"
     "if(t!=='object'&&t!=='function')return{t:'s',v:String(x)};"
     "var i=r.m.get(x);if(i===undefined){i=r.o.length;r.o.push(x);r.m.set(x,i);}"
     "var c='';try{c=Object.prototype.toString.call(x).slice(8,-1);}catch(e){}return{t:'o',i:i,c:c};};"
     "r.call=function(i,n,a,setter){var o=r.o[i];if(o===undefined||o===null)return null;"
     "if(setter&&typeof o[setter]!=='function'){var p=n;o[p]=a[0];return null;}"
     "var f=o[n];if(typeof f==='function')return r.put(f.apply(o,a));"
     "if(a.length===0)return r.put(f);return null;};"
     "r.listen=function(i,type,l,cap,add){var o=r.o[i];var k=type+'#'+l+'#'+cap;"
     "if(add){if(r.l[k])return;r.l[k]=function(e){r.q.push([l,r.put(e).i]);};o.addEventListener(type,r.l[k],cap);}"
     "else if(r.l[k]){o.removeEventListener(type,r.l[k],cap);delete r.l[k];}};"
     "window.__reefDOM=r;})();";

@interface DOMObject : NSObject {
@public
    __weak WebView *_webView;
    NSUInteger _handle;
    NSString *_pageClass;
}
@end

@interface DOMNode : DOMObject @end
@interface DOMDocument : DOMNode @end
@interface DOMElement : DOMNode @end
@interface DOMHTMLElement : DOMElement @end
@interface DOMCSSStyleDeclaration : DOMObject @end
@interface DOMRange : DOMObject @end
@interface DOMEvent : DOMObject @end
@implementation DOMNode @end
@implementation DOMDocument @end
@implementation DOMElement @end
@implementation DOMHTMLElement @end
@implementation DOMCSSStyleDeclaration @end
@implementation DOMRange @end
@implementation DOMEvent @end

// The objects of one web view, by page handle (identity: one DOM object per page object), and its listeners.
@interface ReefDOMState : NSObject
@property (nonatomic, strong) NSMutableDictionary<NSNumber *, DOMObject *> *objects;
@property (nonatomic, strong) NSMutableArray *listeners;   // index = listener number in the page
@property (nonatomic, strong) NSTimer *eventTimer;
@property (nonatomic, weak) id document;                   // the page document the table belongs to
@property (nonatomic) NSUInteger generation;
@end
@implementation ReefDOMState @end

static const void *StateKey = &StateKey;

static ReefDOMState *stateOf(WebView *webView) {
    ReefDOMState *state = objc_getAssociatedObject(webView, StateKey);
    if (!state) {
        state = [ReefDOMState new];
        state.objects = [NSMutableDictionary dictionary];
        state.listeners = [NSMutableArray array];
        objc_setAssociatedObject(webView, StateKey, state, OBJC_ASSOCIATION_RETAIN);
    }
    return state;
}

static NSString *quote(NSString *s) {
    NSData *data = [NSJSONSerialization dataWithJSONObject:@[s ?: @""] options:0 error:nil];
    NSString *array = [[NSString alloc] initWithData:data encoding:NSUTF8StringEncoding];
    return [array substringWithRange:NSMakeRange(1, array.length - 2)];
}

// Runs script in the page (after installing the table when the page is new) and decodes the JSON it returns.
static id evaluate(WebView *webView, NSString *expression) {
    if (!webView)
        return nil;
    NSString *script = [NSString stringWithFormat:@"%@JSON.stringify((function(){var r=window.__reefDOM;return %@;})())", PageSupport, expression];
    NSString *json = [webView stringByEvaluatingJavaScriptFromString:script];
    if (logDOM)
        fprintf(stderr, "dom: %s -> %s\n", expression.UTF8String, json.UTF8String);
    if (json.length == 0)
        return nil;
    id value = [NSJSONSerialization JSONObjectWithData:[json dataUsingEncoding:NSUTF8StringEncoding] options:NSJSONReadingAllowFragments error:nil];
    return value == [NSNull null] ? nil : value;
}

static Class classForPage(NSString *pageClass) {
    if ([pageClass isEqualToString:@"HTMLDocument"] || [pageClass isEqualToString:@"Document"]) return [DOMDocument class];
    if ([pageClass hasPrefix:@"HTML"] && [pageClass hasSuffix:@"Element"]) return [DOMHTMLElement class];
    if ([pageClass hasSuffix:@"Element"]) return [DOMElement class];
    if ([pageClass isEqualToString:@"CSSStyleDeclaration"] || [pageClass isEqualToString:@"CSSStyleProperties"]) return [DOMCSSStyleDeclaration class];
    if ([pageClass isEqualToString:@"Range"]) return [DOMRange class];
    if ([pageClass hasSuffix:@"Event"]) return [DOMEvent class];
    if ([pageClass isEqualToString:@"Text"] || [pageClass isEqualToString:@"Comment"]) return [DOMNode class];
    return [DOMObject class];
}

static DOMObject *objectFor(WebView *webView, NSUInteger handle, NSString *pageClass) {
    ReefDOMState *state = stateOf(webView);
    DOMObject *object = state.objects[@(handle)];
    if (!object) {
        object = [classForPage(pageClass) new];
        object->_webView = webView;
        object->_handle = handle;
        object->_pageClass = pageClass;
        state.objects[@(handle)] = object;
    }
    return object;
}

// A decoded result: {t:'s'|'n'|'b',v} or {t:'o',i,c}.
static id decode(WebView *webView, id result) {
    if (![result isKindOfClass:[NSDictionary class]])
        return nil;
    NSString *type = result[@"t"];
    if ([type isEqualToString:@"o"])
        return objectFor(webView, [result[@"i"] unsignedIntegerValue], result[@"c"]);
    return result[@"v"];
}

static NSString *argument(id value) {
    if (!value) return @"null";
    if ([value isKindOfClass:[DOMObject class]]) return [NSString stringWithFormat:@"r.o[%lu]", (unsigned long)((DOMObject *)value)->_handle];
    if ([value isKindOfClass:[NSString class]]) return quote(value);
    if ([value isKindOfClass:[NSNumber class]]) return [value stringValue];
    return quote([value description]);
}

// Kinds of arguments and results by name (the DOM bindings' types); everything else is an object.
static char resultKind(NSString *name) {
    static NSSet *ints, *bools;
    if (!ints) {
        ints = [NSSet setWithArray:@[@"offsetLeft", @"offsetTop", @"offsetWidth", @"offsetHeight", @"clientWidth", @"clientHeight",
                                     @"clientLeft", @"clientTop", @"scrollLeft", @"scrollTop", @"scrollWidth", @"scrollHeight",
                                     @"length", @"nodeType", @"startOffset", @"endOffset", @"childElementCount", @"tabIndex",
                                     @"keyCode", @"charCode", @"button", @"detail", @"clientX", @"clientY", @"screenX", @"screenY"]];
        bools = [NSSet setWithArray:@[@"isEqualNode", @"hasAttribute", @"hasChildNodes", @"hasAttributes", @"contains", @"collapsed",
                                      @"isContentEditable", @"altKey", @"ctrlKey", @"shiftKey", @"metaKey", @"bubbles", @"cancelable",
                                      @"isSameNode", @"execCommand", @"dispatchEvent"]];
    }
    if ([ints containsObject:name]) return 'i';
    if ([bools containsObject:name]) return 'c';
    return '@';
}

static char argumentKind(NSString *keyword, NSUInteger index) {
    static NSSet *bools, *ints;
    if (!bools) {
        bools = [NSSet setWithArray:@[@"cloneNode", @"useCapture", @"expandEntityReferences", @"deep", @"canBubble", @"cancelable",
                                      @"importNode"]];
        ints = [NSSet setWithArray:@[@"whatToShow", @"offset", @"item", @"type", @"affinity", @"index", @"start", @"end", @"deleteRow"]];
    }
    if ([bools containsObject:keyword]) return 'c';
    if ([ints containsObject:keyword] && !(index == 0 && [keyword isEqualToString:@"type"])) return 'i';
    return '@';
}

static NSArray<NSString *> *keywords(SEL sel) {
    NSString *name = NSStringFromSelector(sel);
    NSMutableArray *parts = [[name componentsSeparatedByString:@":"] mutableCopy];
    [parts removeLastObject];
    return parts;
}

@implementation DOMObject

- (NSString *)description {
    return [NSString stringWithFormat:@"<%@ %lu %@>", NSStringFromClass(self.class), (unsigned long)_handle, _pageClass];
}

- (NSMethodSignature *)methodSignatureForSelector:(SEL)sel {
    NSMethodSignature *own = [super methodSignatureForSelector:sel];
    if (own)
        return own;
    NSArray *parts = keywords(sel);
    NSString *name = parts.count ? parts[0] : NSStringFromSelector(sel);
    NSMutableString *types = [NSMutableString stringWithFormat:@"%c@:", resultKind(name)];
    for (NSUInteger i = 0; i < parts.count; i++)
        [types appendFormat:@"%c", argumentKind(parts[i], i)];
    return [NSMethodSignature signatureWithObjCTypes:types.UTF8String];
}

- (void)forwardInvocation:(NSInvocation *)invocation {
    NSArray<NSString *> *parts = keywords(invocation.selector);
    NSString *name = parts.count ? parts[0] : NSStringFromSelector(invocation.selector);
    NSMutableArray *args = [NSMutableArray array];
    NSMethodSignature *signature = invocation.methodSignature;
    for (NSUInteger i = 0; i < parts.count; i++) {
        const char *type = [signature getArgumentTypeAtIndex:i + 2];
        if (type[0] == '@') {
            __unsafe_unretained id value = nil;
            [invocation getArgument:&value atIndex:i + 2];
            [args addObject:argument(value)];
        } else if (type[0] == 'c' || type[0] == 'B') {
            BOOL value = NO;
            [invocation getArgument:&value atIndex:i + 2];
            [args addObject:value ? @"true" : @"false"];
        } else {
            int value = 0;
            [invocation getArgument:&value atIndex:i + 2];
            [args addObject:[NSString stringWithFormat:@"%d", value]];
        }
    }
    NSString *setter = @"null";
    NSString *jsName = name;
    if (parts.count == 1 && name.length > 3 && [name hasPrefix:@"set"] && isupper([name characterAtIndex:3])) {
        setter = quote(name);
        jsName = [[[name substringWithRange:NSMakeRange(3, 1)] lowercaseString] stringByAppendingString:[name substringFromIndex:4]];
    }
    // ObjC names that differ from the page's
    if ([name isEqualToString:@"getComputedStyle"] || [name isEqualToString:@"computedStyleForElement"]) jsName = @"getComputedStyle";
    NSString *expression;
    if ([name isEqualToString:@"getComputedStyle"])
        expression = [NSString stringWithFormat:@"r.put(window.getComputedStyle(%@,%@))", args[0], args.count > 1 ? args[1] : @"null"];
    else
        expression = [NSString stringWithFormat:@"r.call(%lu,%@,[%@],%@)", (unsigned long)_handle, quote(jsName),
                      [args componentsJoinedByString:@","], setter];
    id result = decode(_webView, evaluate(_webView, expression));
    const char *returnType = signature.methodReturnType;
    if (returnType[0] == '@') {
        __unsafe_unretained id value = result;
        [invocation setReturnValue:&value];
        if (result) CFAutorelease(CFBridgingRetain(result));   // alive for the caller, as a returned object is
    } else if (returnType[0] == 'c' || returnType[0] == 'B') {
        BOOL value = [result respondsToSelector:@selector(boolValue)] && [result boolValue];
        [invocation setReturnValue:&value];
    } else if (returnType[0] == 'i' || returnType[0] == 'I') {
        int value = [result respondsToSelector:@selector(intValue)] ? [result intValue] : 0;
        [invocation setReturnValue:&value];
    }
}

// Names that NSObject has or that need more than a forwarded call
- (NSString *)nodeName { return decode(_webView, evaluate(_webView, [NSString stringWithFormat:@"r.put(r.o[%lu].nodeName)", (unsigned long)_handle])); }
- (NSString *)className { return decode(_webView, evaluate(_webView, [NSString stringWithFormat:@"r.put(r.o[%lu].className)", (unsigned long)_handle])); }
- (void)setClassName:(NSString *)name { evaluate(_webView, [NSString stringWithFormat:@"(r.o[%lu].className=%@,null)", (unsigned long)_handle, quote(name)]); }
- (NSString *)title { return decode(_webView, evaluate(_webView, [NSString stringWithFormat:@"r.put(r.o[%lu].title)", (unsigned long)_handle])); }
- (id)style { return decode(_webView, evaluate(_webView, [NSString stringWithFormat:@"r.put(r.o[%lu].style)", (unsigned long)_handle])); }

- (void)addEventListener:(NSString *)type listener:(id)listener useCapture:(BOOL)capture {
    ReefDOMState *state = stateOf(_webView);
    NSUInteger index = [state.listeners indexOfObjectIdenticalTo:listener];
    if (index == NSNotFound) {
        index = state.listeners.count;
        [state.listeners addObject:listener];
    }
    evaluate(_webView, [NSString stringWithFormat:@"(r.listen(%lu,%@,%lu,%@,true),null)", (unsigned long)_handle, quote(type), (unsigned long)index,
                                                   capture ? @"true" : @"false"]);
    if (!state.eventTimer) {
        __weak WebView *webView = _webView;
        state.eventTimer = [NSTimer timerWithTimeInterval:0.05 repeats:YES block:^(NSTimer *timer) {
            WebView *view = webView;
            if (!view) { [timer invalidate]; return; }
            ReefDOMState *s = stateOf(view);
            NSString *json = [view stringByEvaluatingJavaScriptFromString:
                @"(window.__reefDOM&&window.__reefDOM.q.length)?JSON.stringify(window.__reefDOM.q.splice(0)):''"];
            if (json.length == 0) return;
            NSArray *events = [NSJSONSerialization JSONObjectWithData:[json dataUsingEncoding:NSUTF8StringEncoding] options:0 error:nil];
            for (NSArray *event in events) {
                NSUInteger l = [event[0] unsignedIntegerValue];
                if (l >= s.listeners.count) continue;
                id target = s.listeners[l];
                DOMObject *e = objectFor(view, [event[1] unsignedIntegerValue], @"Event");
                if ([target respondsToSelector:@selector(handleEvent:)])
                    [target performSelector:@selector(handleEvent:) withObject:e];
            }
        }];
        [[NSRunLoop mainRunLoop] addTimer:state.eventTimer forMode:NSRunLoopCommonModes];
    }
}

- (void)removeEventListener:(NSString *)type listener:(id)listener useCapture:(BOOL)capture {
    ReefDOMState *state = stateOf(_webView);
    NSUInteger index = [state.listeners indexOfObjectIdenticalTo:listener];
    if (index == NSNotFound) return;
    evaluate(_webView, [NSString stringWithFormat:@"(r.listen(%lu,%@,%lu,%@,false),null)", (unsigned long)_handle, quote(type), (unsigned long)index,
                                                   capture ? @"true" : @"false"]);
}

- (id)webFrame { return [_webView mainFrame]; }
@end

// A web view that does not draw its background (-setDrawsBackground:NO) shows the views behind it through the page on
// macOS. Reef's page always has an opaque base colour, so the page gets the colour of what is behind it instead, as the
// first (lowest priority) style sheet: the root's background. The colour is read from the superview drawn without the
// web view. (Tumult Hype: the scene editor's grey surroundings, drawn by the view behind the page.)
static const void *BackgroundKey = &BackgroundKey;
static void followBackground(WebView *webView) {
    if (!webView.superview || [webView drawsBackground]) return;
    NSView *behind = webView.superview;
    NSRect r = NSMakeRect(NSMinX(webView.frame) + 1, NSMinY(webView.frame) + 1, 1, 1);
    NSString *color = objc_getAssociatedObject(webView, BackgroundKey);
    if (!color) {
        BOOL hidden = webView.hidden;
        webView.hidden = YES;
        NSBitmapImageRep *rep = [behind bitmapImageRepForCachingDisplayInRect:r];
        if (rep) [behind cacheDisplayInRect:r toBitmapImageRep:rep];
        webView.hidden = hidden;
        NSColor *c = [[rep colorAtX:0 y:0] colorUsingColorSpace:[NSColorSpace sRGBColorSpace]];
        if (!c) return;
        color = [NSString stringWithFormat:@"rgba(%d,%d,%d,%.3f)", (int)lround(c.redComponent * 255), (int)lround(c.greenComponent * 255),
                 (int)lround(c.blueComponent * 255), c.alphaComponent];
        objc_setAssociatedObject(webView, BackgroundKey, color, OBJC_ASSOCIATION_RETAIN);
    }
    [webView stringByEvaluatingJavaScriptFromString:[NSString stringWithFormat:
        @"(function(){if(!document.documentElement||document.getElementById('__reefBackground'))return;var s=document.createElement('style');"
         "s.id='__reefBackground';s.textContent='html{background-color:%@}';var h=document.head||document.documentElement;"
         "h.insertBefore(s,h.firstChild);})()", color]];
}

// -[WebFrame DOMDocument]: the page's document (a new page gets a new table, so the objects of the old one are dropped).
static id frameDOMDocument(id self, SEL _cmd) {
    WebView *webView = [self webView];
    if (!webView) return nil;
    ReefDOMState *state = stateOf(webView);
    NSNumber *fresh = evaluate(webView, @"(r.fresh===undefined?(r.fresh=1,1):0)");
    if (fresh.intValue == 1) {
        [state.objects removeAllObjects];
        [state.listeners removeAllObjects];
    }
    followBackground(webView);
    return objectFor(webView, 0, @"HTMLDocument");
}

// -[WebView computedStyleForElement:pseudoElement:]
static id viewComputedStyle(WebView *self, SEL _cmd, DOMObject *element, NSString *pseudo) {
    if (![element isKindOfClass:[DOMObject class]]) return nil;
    return decode(self, evaluate(self, [NSString stringWithFormat:@"r.put(window.getComputedStyle(r.o[%lu],%@))", (unsigned long)element->_handle,
                                                                    pseudo.length ? quote(pseudo) : @"null"]));
}

// -[WebView selectedDOMRange], -[WebView setSelectedDOMRange:affinity:]
static id viewSelectedRange(WebView *self, SEL _cmd) {
    return decode(self, evaluate(self, @"(function(){var s=window.getSelection();return s&&s.rangeCount?r.put(s.getRangeAt(0)):null;})()"));
}

static void viewSetSelectedRange(WebView *self, SEL _cmd, DOMObject *range, NSUInteger affinity) {
    NSString *r = [range isKindOfClass:[DOMObject class]] ? [NSString stringWithFormat:@"r.o[%lu]", (unsigned long)range->_handle] : @"null";
    evaluate(self, [NSString stringWithFormat:@"(function(){var s=window.getSelection();s.removeAllRanges();if(%@)s.addRange(%@);return null;})()", r, r]);
}

static const void *EditingDelegateKey = &EditingDelegateKey;
static void viewSetEditingDelegate(WebView *self, SEL _cmd, id delegate) {
    objc_setAssociatedObject(self, EditingDelegateKey, delegate, OBJC_ASSOCIATION_ASSIGN);
}
static id viewEditingDelegate(WebView *self, SEL _cmd) { return objc_getAssociatedObject(self, EditingDelegateKey); }

// The frame view: WebFrameView holds a scroll view (WebDynamicScrollBarsView) whose document view (WebHTMLView) has the
// size of the page's document and whose clip view's bounds origin is the page's scroll position. The page is drawn by the
// web view's own subview above them; these views draw nothing and take no events. Their geometry follows the page.
@interface WebHTMLView : NSView @end
@implementation WebHTMLView
- (BOOL)isFlipped { return YES; }
- (NSView *)hitTest:(NSPoint)point { return nil; }
@end

@interface WebDynamicScrollBarsView : NSScrollView @end
@implementation WebDynamicScrollBarsView
- (NSView *)hitTest:(NSPoint)point { return nil; }
@end

@interface WebFrameView : NSView
@property (nonatomic, weak) id webFrame;
@property (nonatomic, strong) WebDynamicScrollBarsView *scrollView;
@property (nonatomic) BOOL allowsScrolling;
@end

@interface ReefPageClipView : NSClipView @end
@implementation ReefPageClipView
- (BOOL)isFlipped { return YES; }
- (NSView *)hitTest:(NSPoint)point { return nil; }
// scrolling the clip view (scrollPoint:, scrollRectToVisible:) scrolls the page
- (void)scrollToPoint:(NSPoint)point {
    [super scrollToPoint:point];
    WebFrameView *frameView = (WebFrameView *)self.superview.superview;
    WebView *webView = [frameView.webFrame webView];
    [webView stringByEvaluatingJavaScriptFromString:[NSString stringWithFormat:@"window.scrollTo(%g,%g)", point.x, point.y]];
}
@end

@implementation WebFrameView
- (instancetype)initWithFrame:(NSRect)frame {
    if ((self = [super initWithFrame:frame])) {
        _allowsScrolling = YES;
        _scrollView = [[WebDynamicScrollBarsView alloc] initWithFrame:self.bounds];
        _scrollView.autoresizingMask = NSViewWidthSizable | NSViewHeightSizable;
        _scrollView.drawsBackground = NO;
        _scrollView.hasVerticalScroller = NO;
        _scrollView.hasHorizontalScroller = NO;
        ReefPageClipView *clip = [[ReefPageClipView alloc] initWithFrame:self.bounds];
        clip.drawsBackground = NO;
        _scrollView.contentView = clip;
        _scrollView.documentView = [[WebHTMLView alloc] initWithFrame:self.bounds];
        [self addSubview:_scrollView];
    }
    return self;
}
- (NSView *)hitTest:(NSPoint)point { return nil; }
- (BOOL)isOpaque { return NO; }
- (NSView *)documentView { return _scrollView.documentView; }

// Takes the page's document size and scroll position.
- (void)reefFollowPage {
    static BOOL following;   // observers of the scroll view's changes ask for the frame view again
    WebView *webView = [_webFrame webView];
    if (!webView || following) return;
    following = YES;
    [self reefFollow:webView];
    following = NO;
}

- (void)reefFollow:(WebView *)webView {
    if (!NSEqualRects(self.frame, webView.bounds)) self.frame = webView.bounds;
    followBackground(webView);
    NSString *json = [webView stringByEvaluatingJavaScriptFromString:
        @"(function(){var d=document.documentElement;if(!d)return '';return JSON.stringify([d.scrollWidth,d.scrollHeight,window.scrollX,window.scrollY]);})()"];
    if (json.length == 0) return;
    NSArray *v = [NSJSONSerialization JSONObjectWithData:[json dataUsingEncoding:NSUTF8StringEncoding] options:0 error:nil];
    if (v.count != 4) return;
    NSSize size = NSMakeSize(MAX([v[0] doubleValue], self.bounds.size.width), MAX([v[1] doubleValue], self.bounds.size.height));
    NSView *document = _scrollView.documentView;
    if (!NSEqualSizes(document.frame.size, size)) [document setFrameSize:size];
    NSPoint scroll = NSMakePoint([v[2] doubleValue], [v[3] doubleValue]);
    NSClipView *clip = _scrollView.contentView;
    if (fabs(clip.bounds.origin.x - scroll.x) > 0.5 || fabs(clip.bounds.origin.y - scroll.y) > 0.5) {
        [clip setBoundsOrigin:scroll];
        [_scrollView reflectScrolledClipView:clip];
    }
}
@end

static const void *FrameViewKey = &FrameViewKey;
static id frameFrameView(id self, SEL _cmd) {
    WebFrameView *frameView = objc_getAssociatedObject(self, FrameViewKey);
    WebView *webView = [self webView];
    if (!frameView && webView) {
        frameView = [[WebFrameView alloc] initWithFrame:webView.bounds];
        frameView.webFrame = self;
        frameView.autoresizingMask = NSViewWidthSizable | NSViewHeightSizable;
        [webView addSubview:frameView positioned:NSWindowBelow relativeTo:nil];
        objc_setAssociatedObject(self, FrameViewKey, frameView, OBJC_ASSOCIATION_RETAIN);
        __weak WebFrameView *weak = frameView;
        NSTimer *timer = [NSTimer timerWithTimeInterval:0.1 repeats:YES block:^(NSTimer *t) {
            WebFrameView *v = weak;
            if (!v) { [t invalidate]; return; }
            if (v.window) [v reefFollowPage];
        }];
        [[NSRunLoop mainRunLoop] addTimer:timer forMode:NSRunLoopCommonModes];
        [frameView reefFollowPage];
    }
    return frameView;
}

// Added to the class itself (Reef's WebFrame inherits from a stub class that answers every message with nil).
static void add(Class c, SEL sel, IMP imp, const char *types) {
    if (c) class_addMethod(c, sel, imp, types);
}

// Debug aid: REEF_EVAL="seconds:script" evaluates the script in every web view's page that many seconds after launch
// and prints the result (for example document.body.outerHTML).
static void collectWebViews(NSView *view, NSMutableArray *found) {
    if ([view isKindOfClass:NSClassFromString(@"WebView")]) [found addObject:view];
    for (NSView *sub in view.subviews) collectWebViews(sub, found);
}

__attribute__((constructor)) static void ReefWebKitDOM(void) {
    logDOM = getenv("REEF_LOG_DOM") != NULL;
    const char *eval = getenv("REEF_EVAL");
    if (eval) {
        NSString *spec = [NSString stringWithUTF8String:eval];
        NSRange colon = [spec rangeOfString:@":"];
        double seconds = [[spec substringToIndex:colon.location] doubleValue];
        NSString *script = [spec substringFromIndex:colon.location + 1];
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(seconds * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
            NSMutableArray *views = [NSMutableArray array];
            for (NSWindow *w in NSApp.windows) collectWebViews(w.contentView, views);
            for (WebView *v in views)
                fprintf(stderr, "eval %s: %s\n", NSStringFromRect(v.frame).UTF8String, [v stringByEvaluatingJavaScriptFromString:script].UTF8String);
            fflush(stderr);
        });
    }
    Class frame = NSClassFromString(@"WebFrame");
    add(frame, @selector(DOMDocument), (IMP)frameDOMDocument, "@@:");
    add(frame, NSSelectorFromString(@"frameView"), (IMP)frameFrameView, "@@:");
    Class view = NSClassFromString(@"WebView");
    add(view, NSSelectorFromString(@"computedStyleForElement:pseudoElement:"), (IMP)viewComputedStyle, "@@:@@");
    add(view, NSSelectorFromString(@"selectedDOMRange"), (IMP)viewSelectedRange, "@@:");
    add(view, NSSelectorFromString(@"setSelectedDOMRange:affinity:"), (IMP)viewSetSelectedRange, "v@:@Q");
    add(view, NSSelectorFromString(@"setEditingDelegate:"), (IMP)viewSetEditingDelegate, "v@:@");
    add(view, NSSelectorFromString(@"editingDelegate"), (IMP)viewEditingDelegate, "@@:");
}
