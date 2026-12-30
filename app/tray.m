// The icon in the menu bar and its menu. Blood's `ui` has none.
// The menu is built when it opens, from the text of the last bloovm_tray_set. What the person picks
// goes into a pipe as a line, so the main loop reads it like any other input.
#import <AppKit/AppKit.h>
#include <fcntl.h>
#include <unistd.h>

static NSStatusItem *g_item;
static NSString *g_state = @"";
static int g_pipe[2] = {-1, -1};

static void say(NSString *line) {
    NSData *d = [[line stringByAppendingString:@"\n"] dataUsingEncoding:NSUTF8StringEncoding];
    (void)!write(g_pipe[1], d.bytes, d.length);
}

void bloovm_say(NSString *line) { if (g_pipe[1] >= 0) say(line); } // for web.m

static NSBezierPath *circle(NSPoint c, double r) {
    return [NSBezierPath bezierPathWithOvalInRect:NSMakeRect(c.x - r, c.y - r, 2 * r, 2 * r)];
}

// The heart of the app icon: seven nodes in a wheel, a spark in the middle. A template: macOS makes
// it black or white, as the menu bar needs.
NSImage *bloovm_tray_image(void) {
    NSImage *image = [NSImage imageWithSize:NSMakeSize(18, 18) flipped:NO drawingHandler:^BOOL(NSRect r) {
        (void)r;
        NSPoint c = NSMakePoint(9, 8.7);
        NSPoint node[7];
        NSBezierPath *wheel = [NSBezierPath bezierPath];
        for (int i = 0; i < 7; i++) {
            double a = M_PI_2 - i * 2 * M_PI / 7;
            node[i] = NSMakePoint(c.x + 7.1 * cos(a), c.y + 7.1 * sin(a));
            [wheel moveToPoint:c];
            [wheel lineToPoint:node[i]];
        }
        for (int i = 0; i < 7; i++) {
            [wheel moveToPoint:node[i]];
            [wheel lineToPoint:node[(i + 1) % 7]];
        }
        wheel.lineWidth = 0.9;
        [NSColor.blackColor set];
        [wheel stroke];
        for (int i = 0; i < 7; i++) [circle(node[i], 1.85) fill];
        NSBezierPath *spark = [NSBezierPath bezierPath];
        [spark moveToPoint:NSMakePoint(c.x, c.y + 3.9)];
        for (int i = 1; i <= 4; i++) {
            double to = M_PI_2 - i * M_PI_2, mid = to + M_PI_4;
            NSPoint pull = NSMakePoint(c.x + 1.3 * cos(mid), c.y + 1.3 * sin(mid));
            [spark curveToPoint:NSMakePoint(c.x + 3.9 * cos(to), c.y + 3.9 * sin(to)) controlPoint1:pull controlPoint2:pull];
        }
        [spark closePath];
        spark.lineWidth = 1.7;
        spark.lineJoinStyle = NSLineJoinStyleRound;
        // Holes in the nodes, and a gap around the spark.
        NSGraphicsContext.currentContext.compositingOperation = NSCompositingOperationDestinationOut;
        for (int i = 0; i < 7; i++) [circle(node[i], 0.8) fill];
        [spark stroke];
        NSGraphicsContext.currentContext.compositingOperation = NSCompositingOperationSourceOver;
        [spark fill];
        return YES;
    }];
    image.template = YES;
    image.accessibilityDescription = @"bloovm";
    return image;
}

static NSImage *dot(NSString *phase) {
    NSColor *c = [phase isEqualToString:@"Running"] ? NSColor.systemGreenColor
        : [phase isEqualToString:@"Failed"] ? NSColor.systemRedColor
        : [phase isEqualToString:@"Stopped"] ? NSColor.tertiaryLabelColor : NSColor.systemOrangeColor;
    return [NSImage imageWithSize:NSMakeSize(10, 10) flipped:NO drawingHandler:^BOOL(NSRect r) {
        [c setFill];
        [[NSBezierPath bezierPathWithOvalInRect:NSInsetRect(r, 1, 1)] fill];
        return YES;
    }];
}

@interface BloovmTray : NSObject <NSMenuDelegate>
@end
@implementation BloovmTray
- (void)pick:(NSMenuItem *)i { say(i.representedObject); }
- (void)reopen:(NSAppleEventDescriptor *)e reply:(NSAppleEventDescriptor *)r { (void)e; (void)r; say(@"open"); }
- (NSMenuItem *)add:(NSString *)title does:(NSString *)line symbol:(NSString *)symbol to:(NSMenu *)menu {
    NSMenuItem *i = [menu addItemWithTitle:title action:@selector(pick:) keyEquivalent:@""];
    i.target = self;
    i.representedObject = line;
    if (symbol) i.image = [NSImage imageWithSystemSymbolName:symbol accessibilityDescription:nil];
    return i;
}
- (void)menuNeedsUpdate:(NSMenu *)menu {
    [menu removeAllItems];
    // One line for each sandbox: name, phase, and whether it lives.
    for (NSString *line in [g_state componentsSeparatedByString:@"\n"]) {
        NSArray<NSString *> *p = [line componentsSeparatedByString:@"\t"];
        if (p.count < 3) continue;
        NSString *name = p[0], *phase = p[1];
        NSMenuItem *i = [menu addItemWithTitle:[NSString stringWithFormat:@"%@  %@", name, phase] action:nil keyEquivalent:@""];
        i.image = dot(phase);
        NSMenu *sub = [[NSMenu alloc] init];
        [self add:@"Show" does:[@"open\t" stringByAppendingString:name] symbol:@"macwindow" to:sub];
        if ([phase isEqualToString:@"Running"])
            [self add:@"Terminal" does:[@"terminal\t" stringByAppendingString:name] symbol:@"terminal" to:sub];
        if ([p[2] isEqualToString:@"1"]) [self add:@"Stop" does:[@"stop\t" stringByAppendingString:name] symbol:@"stop.fill" to:sub];
        else [self add:@"Start" does:[@"start\t" stringByAppendingString:name] symbol:@"play.fill" to:sub];
        i.submenu = sub;
    }
    if (menu.numberOfItems == 0) [menu addItemWithTitle:@"No sandboxes" action:nil keyEquivalent:@""];
    [menu addItem:NSMenuItem.separatorItem];
    [self add:@"Open bloovm" does:@"open" symbol:@"macwindow" to:menu];
    [self add:@"New Sandbox…" does:@"new" symbol:@"plus" to:menu];
    [menu addItem:NSMenuItem.separatorItem];
    [self add:@"Quit bloovm" does:@"quit" symbol:nil to:menu].toolTip = @"Sandboxes keep running.";
}
@end
static BloovmTray *g_tray;

// Shows the icon. Returns the end of the pipe to read from, or -1.
int32_t bloovm_tray_open(void) {
    if (g_item) return g_pipe[0];
    if (pipe(g_pipe) != 0) return -1;
    for (int i = 0; i < 2; i++) {
        fcntl(g_pipe[i], F_SETFL, O_NONBLOCK);
        fcntl(g_pipe[i], F_SETFD, FD_CLOEXEC);
    }
    g_tray = [[BloovmTray alloc] init];
    g_item = [NSStatusBar.systemStatusBar statusItemWithLength:NSVariableStatusItemLength];
    g_item.button.image = bloovm_tray_image();
    g_item.button.imagePosition = NSImageLeading;
    g_item.button.toolTip = @"bloovm";
    g_item.autosaveName = @"bloovm";
    NSMenu *menu = [[NSMenu alloc] init];
    menu.delegate = g_tray;
    g_item.menu = menu;
    // A second launch, from Finder or the Dock, shows the window again.
    [NSAppleEventManager.sharedAppleEventManager setEventHandler:g_tray andSelector:@selector(reopen:reply:)
        forEventClass:kCoreEventClass andEventID:kAEReopenApplication];
    return g_pipe[0];
}

// `running` stands beside the icon when it isn't 0.
void bloovm_tray_set(const uint8_t *text, size_t len, uint64_t running) {
    @autoreleasepool {
        NSString *s = [[NSString alloc] initWithBytes:text length:len encoding:NSUTF8StringEncoding];
        if (s) g_state = s;
        g_item.button.title = running ? [NSString stringWithFormat:@" %llu", running] : @"";
    }
}

// Reads what was picked. 0 when there is nothing.
int64_t bloovm_tray_read(uint8_t *into, size_t len) {
    ssize_t n = read(g_pipe[0], into, len);
    return n > 0 ? n : 0;
}

// With a window the app is in the Dock; without one it is in the menu bar only.
void bloovm_tray_dock(bool visible) {
    @autoreleasepool {
        [NSApp setActivationPolicy:visible ? NSApplicationActivationPolicyRegular : NSApplicationActivationPolicyAccessory];
        if (visible) [NSApp activateIgnoringOtherApps:YES];
    }
}
