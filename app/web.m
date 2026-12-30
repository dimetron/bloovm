// Pages of a sandbox, shown inside the window by WebKit. What they say comes from the guest, so they run no
// script and load nothing but the files of their own folder. A click on a link is told to the main loop.
#import <AppKit/AppKit.h>
#import <WebKit/WebKit.h>

void bloovm_say(NSString *line); // tray.m

static NSString *text(const uint8_t *p, size_t n) {
    return [[NSString alloc] initWithBytes:p length:n encoding:NSUTF8StringEncoding] ?: @"";
}

@interface BloovmPage : WKWebView <WKNavigationDelegate>
@property(copy) NSString *folder;
@property(copy) void (^loaded)(void);
@end

@implementation BloovmPage
// Nothing may be fetched from the network: a page could tell others that it is being read.
+ (void)make:(void (^)(BloovmPage *))then {
    NSString *rules = @"[{\"trigger\":{\"url-filter\":\".*\"},\"action\":{\"type\":\"block\"}},"
                       "{\"trigger\":{\"url-filter\":\"^file:\"},\"action\":{\"type\":\"ignore-previous-rules\"}},"
                       "{\"trigger\":{\"url-filter\":\"^data:\"},\"action\":{\"type\":\"ignore-previous-rules\"}}]";
    WKContentRuleListStore *store = [WKContentRuleListStore storeWithURL:[NSURL fileURLWithPath:NSTemporaryDirectory()]];
    [store compileContentRuleListForIdentifier:@"bloovm" encodedContentRuleList:rules completionHandler:^(WKContentRuleList *list, NSError *e) {
        if (!list) { NSLog(@"no preview: %@", e); return then(nil); }
        WKWebViewConfiguration *c = [[WKWebViewConfiguration alloc] init];
        c.websiteDataStore = WKWebsiteDataStore.nonPersistentDataStore;
        c.defaultWebpagePreferences.allowsContentJavaScript = NO;
        c.preferences.javaScriptCanOpenWindowsAutomatically = NO;
        [c.userContentController addContentRuleList:list];
        BloovmPage *p = [[BloovmPage alloc] initWithFrame:NSMakeRect(0, 0, 900, 700) configuration:c];
        p.navigationDelegate = p;
        then(p);
    }];
}
- (void)open:(NSString *)folder {
    self.folder = folder;
    NSURL *dir = [NSURL fileURLWithPath:folder isDirectory:YES];
    [self loadFileURL:[dir URLByAppendingPathComponent:@"index.html"] allowingReadAccessToURL:dir];
}
- (void)webView:(WKWebView *)w decidePolicyForNavigationAction:(WKNavigationAction *)a decisionHandler:(void (^)(WKNavigationActionPolicy))decide {
    (void)w;
    NSURL *u = a.request.URL;
    // The page itself, and places in it.
    if (u.isFileURL && a.targetFrame.isMainFrame && [u.path.stringByResolvingSymlinksInPath isEqualToString:[self.folder stringByAppendingPathComponent:@"index.html"].stringByResolvingSymlinksInPath])
        return decide(WKNavigationActionPolicyAllow);
    decide(WKNavigationActionPolicyCancel);
    // Without scripts only a person can do this.
    NSString *to = u.absoluteString;
    if (a.navigationType == WKNavigationTypeLinkActivated && to.length < 900) bloovm_say([@"link\t" stringByAppendingString:to]);
}
- (void)webView:(WKWebView *)w didFinishNavigation:(WKNavigation *)n { (void)w; (void)n; if (self.loaded) self.loaded(); }
- (void)willOpenMenu:(NSMenu *)menu withEvent:(NSEvent *)e {
    (void)e;
    for (NSMenuItem *i in menu.itemArray.copy)
        if (![i.identifier isEqualToString:@"WKMenuItemIdentifierCopy"]) [menu removeItem:i];
}
- (BOOL)performKeyEquivalent:(NSEvent *)e {
    if ((e.modifierFlags & NSEventModifierFlagDeviceIndependentFlagsMask) == NSEventModifierFlagCommand && self.window.firstResponder != nil &&
        [self.window.firstResponder isKindOfClass:NSView.class] && [(NSView *)self.window.firstResponder isDescendantOf:self]) {
        if ([e.charactersIgnoringModifiers isEqualToString:@"c"]) return [NSApp sendAction:@selector(copy:) to:nil from:self];
        if ([e.charactersIgnoringModifiers isEqualToString:@"a"]) return [NSApp sendAction:@selector(selectAll:) to:nil from:self];
    }
    return [super performKeyEquivalent:e];
}
- (void)keyDown:(NSEvent *)e {
    if (e.keyCode == 53) bloovm_say(@"unlink"); // Esc
    else [super keyDown:e];
}
@end

static BloovmPage *g_page;
static NSString *g_wanted = @"";
static NSRect g_place;

static void place(void) {
    NSView *in = g_page.superview;
    if (!in) return;
    // The place is given from the top left.
    NSRect r = g_place;
    if (!in.isFlipped) r.origin.y = in.bounds.size.height - r.origin.y - r.size.height;
    if (!NSEqualRects(g_page.frame, r)) g_page.frame = r;
}

static void attach(void) {
    NSWindow *window = nil;
    for (NSWindow *w in NSApp.windows)
        if ((w.styleMask & NSWindowStyleMaskTitled) && w.contentView && [w.title isEqualToString:@"bloovm"]) window = w;
    if (!window) return;
    if (g_page.superview != window.contentView) [window.contentView addSubview:g_page];
    place();
}

// Shows the page in `folder` at this place of the window, or none if it is empty.
void bloovm_web_show(const uint8_t *folder, size_t len, double x, double y, double w, double h) {
    @autoreleasepool {
        NSString *to = text(folder, len);
        g_place = NSMakeRect(x, y, w, h);
        if (to.length == 0) {
            g_wanted = @"";
            NSWindow *window = g_page.window;
            BOOL had = [window.firstResponder isKindOfClass:NSView.class] && [(NSView *)window.firstResponder isDescendantOf:g_page];
            NSView *back = g_page.superview;
            [g_page removeFromSuperview];
            if (had) [window makeFirstResponder:back];
            return;
        }
        if (![to isEqualToString:g_wanted]) {
            g_wanted = to;
            if (g_page && [g_page.folder isEqualToString:to]) return attach();
            if (g_page) { [g_page open:to]; return attach(); }
            [BloovmPage make:^(BloovmPage *p) {
                if (!p || g_page) return;
                g_page = p;
                if (g_wanted.length == 0) return;
                [p open:g_wanted];
                attach();
            }];
        } else if (g_page) attach();
    }
}

// A picture of a page, for tests: `bloovm _web FOLDER FILE`.
int32_t bloovm_web_shot(const uint8_t *folder, size_t len, const uint8_t *file, size_t file_len) {
    @autoreleasepool {
        [NSApplication sharedApplication];
        NSString *from = text(folder, len), *to = text(file, file_len);
        __block int32_t done = -1;
        __block BloovmPage *page;
        [BloovmPage make:^(BloovmPage *p) {
            if (!p) { done = 1; return; }
            page = p;
            p.loaded = ^{
                [page takeSnapshotWithConfiguration:nil completionHandler:^(NSImage *image, NSError *e) {
                    (void)e;
                    NSBitmapImageRep *rep = image ? [NSBitmapImageRep imageRepWithData:image.TIFFRepresentation] : nil;
                    done = [[rep representationUsingType:NSBitmapImageFileTypePNG properties:@{}] writeToFile:to atomically:YES] ? 0 : 1;
                }];
            };
            [p open:from];
        }];
        NSDate *end = [NSDate dateWithTimeIntervalSinceNow:20];
        while (done < 0 && end.timeIntervalSinceNow > 0) [NSRunLoop.currentRunLoop runMode:NSDefaultRunLoopMode beforeDate:[NSDate dateWithTimeIntervalSinceNow:0.05]];
        return done;
    }
}
