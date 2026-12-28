#import "KeysEditor.h"
#import "Games.h"
#import "Trackpad.h"
#import <UniformTypeIdentifiers/UniformTypeIdentifiers.h>

// The controller is drawn in 940 x 560 coordinates. Every button has a shape to click and a label with its keys next to it.
enum { ROUND, BAR, CROSS, TICK, ZONE, SMALL, NONE };
typedef struct {
	const char *id;
	int shape;
	double x, y, w, h;
	const char *name;
	double kx, ky, kw;
	int al;
} Spot; // al: label left of the point, centred or right of it
static const Spot P[] = {
    {"l2", BAR, 200, 50, 190, 34, "L2", 214, 50, 150, 0},
    {"l1", BAR, 200, 90, 190, 28, "L1", 214, 90, 150, 0},
    {"r2", BAR, 740, 50, 190, 34, "R2", 754, 50, 150, 0},
    {"r1", BAR, 740, 90, 190, 28, "R1", 754, 90, 150, 0},
    {"touch", ZONE, 470, 186, 290, 130, "Touchpad", 470, 198, 220, 0},
    {"create", SMALL, 303, 152, 13, 28, "", 290, 152, 74, -1},
    {"opt", SMALL, 637, 152, 13, 28, "", 650, 152, 74, 1},
    {"du", CROSS, 190, 217, 30, 32, "0", 190, 186, 110, 0},
    {"dd", CROSS, 190, 285, 30, 32, "1", 190, 316, 110, 0},
    {"dl", CROSS, 156, 251, 32, 30, "2", 134, 251, 74, -1},
    {"dr", CROSS, 224, 251, 32, 30, "3", 246, 251, 74, 1},
    {"tr", ROUND, 750, 214, 34, 34, "△", 750, 183, 110, 0},
    {"x", ROUND, 750, 288, 34, 34, "✕", 750, 319, 110, 0},
    {"sq", ROUND, 713, 251, 34, 34, "□", 690, 251, 72, -1},
    {"o", ROUND, 787, 251, 34, 34, "○", 810, 251, 72, 1},
    {"l3", ROUND, 330, 376, 62, 62, "L3", 330, 385, 58, 0},
    {"lu", TICK, 330, 338, 22, 14, "0", 330, 315, 100, 0},
    {"ld", TICK, 330, 414, 22, 14, "1", 330, 437, 100, 0},
    {"ll", TICK, 292, 376, 14, 22, "2", 278, 376, 80, -1},
    {"lr", TICK, 368, 376, 14, 22, "3", 382, 376, 60, 1},
    {"r3", ROUND, 610, 376, 62, 62, "R3", 610, 385, 58, 0},
    {"ru", TICK, 610, 338, 22, 14, "0", 610, 315, 100, 0},
    {"rd", TICK, 610, 414, 22, 14, "1", 610, 437, 100, 0},
    {"rl", TICK, 572, 376, 14, 22, "2", 558, 376, 60, -1},
    {"rr", TICK, 648, 376, 14, 22, "3", 662, 376, 80, 1},
    {"ps", ROUND, 470, 390, 30, 30, "PS", 470, 418, 60, 0},
    {"walk", NONE, 320, 500, 0, 0, "Walk Slowly", 320, 522, 110, 0},
    {"mic", NONE, 470, 500, 0, 0, "Talk in Voice Chat", 470, 522, 110, 0},
    {"layout", NONE, 620, 500, 0, 0, "Switch Layout", 620, 522, 110, 0},
};
#define SPOTS ((int)(sizeof P / sizeof *P))
#define TOP 28 // empty space at the top of the drawing

// Set All Keys asks for the buttons in this order: movement, then what the right hand does, then the rest
static const char *const ROW[] = {"lu", "ll", "ld", "lr", "walk", "x",  "o",  "sq", "tr",  "l1",     "l2",    "r1", "r2",  "l3",    "r3",
                                  "du", "dl", "dd", "dr", "ru",   "rl", "rd", "rr", "opt", "create", "touch", "ps", "mic", "layout"};

static void words(NSString *t, double x, double y, double size, NSColor *c, double maxW) { // a line of text centred on a point
	NSMutableParagraphStyle *s = [NSMutableParagraphStyle new];
	s.alignment = NSTextAlignmentCenter;
	s.lineBreakMode = NSLineBreakByTruncatingTail;
	NSDictionary *a = @{
		NSFontAttributeName : [NSFont systemFontOfSize:size weight:NSFontWeightMedium],
		NSForegroundColorAttributeName : c,
		NSParagraphStyleAttributeName : s
	};
	double h = [t sizeWithAttributes:a].height;
	[t drawInRect:NSMakeRect(x - maxW / 2, y - h / 2, maxW, h) withAttributes:a];
}

@interface KeyCap : NSButton
@property BOOL waits, lit, chosen, empty, stays;
@end
@implementation KeyCap
- (void)drawRect:(NSRect)r {
	NSBezierPath *p = [NSBezierPath bezierPathWithRoundedRect:NSInsetRect(self.bounds, 0.75, 0.75) xRadius:5 yRadius:5];
	[self.waits    ? NSColor.systemOrangeColor
	    : self.lit ? NSColor.controlAccentColor
	               : [NSColor colorWithWhite:self.empty ? 0.2 : 0.93 alpha:1] setFill];
	[p fill];
	if ((self.chosen || self.stays) && !self.waits) {
		[self.chosen ? NSColor.systemOrangeColor : self.lit ? NSColor.whiteColor : NSColor.controlAccentColor setStroke];
		p.lineWidth = self.chosen ? 1.5 : 2;
		[p stroke];
	}
	words(self.title, NSMidX(self.bounds), NSMidY(self.bounds), 11,
	      self.lit                    ? NSColor.whiteColor
	      : self.empty && !self.waits ? [NSColor colorWithWhite:0.6 alpha:1]
	                                  : NSColor.blackColor,
	      self.bounds.size.width - 6);
}
@end

@interface PadView : NSView
@property int chosen, hover; // spots on the drawing, -1 if none
@property BOOL waits, alone; // alone: the game has one layout
@property (copy) NSIndexSet *lit;
@property (copy) void (^pick)(int spot);
- (int)spotAt:(NSPoint)p;
@end
@implementation PadView
- (instancetype)initWithFrame:(NSRect)f {
	self = [super initWithFrame:f];
	_chosen = _hover = -1;
	[self addTrackingArea:[[NSTrackingArea alloc] initWithRect:NSZeroRect
	                                                   options:NSTrackingMouseMoved | NSTrackingMouseEnteredAndExited |
	                                                           NSTrackingActiveInKeyWindow | NSTrackingInVisibleRect
	                                                     owner:self
	                                                  userInfo:nil]];
	return self;
}
- (BOOL)isFlipped {
	return YES;
}
- (NSSize)intrinsicContentSize {
	return NSMakeSize(940, 560 - TOP);
}
- (int)spotAt:(NSPoint)p { // stick arrows win over the circle under them
	p.y += TOP;
	int best = -1;
	for (int i = 0; i < SPOTS; i++)
		if (P[i].shape != NONE && fabs(p.x - P[i].x) <= P[i].w / 2 + 2 && fabs(p.y - P[i].y) <= P[i].h / 2 + 2 &&
		    (best < 0 || P[i].shape == TICK))
			best = i;
	return best;
}
- (void)mouseMoved:(NSEvent *)e {
	int h = [self spotAt:[self convertPoint:e.locationInWindow fromView:nil]];
	if (h != _hover) {
		_hover = h;
		self.needsDisplay = YES;
	}
	[h >= 0 ? NSCursor.pointingHandCursor : NSCursor.arrowCursor set];
}
- (void)mouseExited:(NSEvent *)e {
	_hover = -1;
	self.needsDisplay = YES;
	[NSCursor.arrowCursor set];
}
- (void)mouseDown:(NSEvent *)e {
	int i = [self spotAt:[self convertPoint:e.locationInWindow fromView:nil]];
	if (i >= 0) self.pick(i);
}
- (NSColor *)color:(int)i {
	return i == _chosen             ? (_waits ? NSColor.systemOrangeColor : [NSColor.systemOrangeColor colorWithAlphaComponent:0.6])
	       : [_lit containsIndex:i] ? NSColor.controlAccentColor
	                                : [NSColor colorWithWhite:i == _hover ? 0.5 : 0.33 alpha:1];
}
- (void)drawRect:(NSRect)r {
	NSAffineTransform *t = [NSAffineTransform transform];
	[t translateXBy:0 yBy:-TOP];
	[t concat];
	NSBezierPath *b = [NSBezierPath bezierPath];
	[b moveToPoint:NSMakePoint(470, 112)]; // body: the left half, the right one is mirrored
	static const double C[][6] = {{420, 112, 360, 112, 310, 112}, {250, 106, 150, 104, 110, 130}, {62, 165, 48, 300, 38, 400},
	                              {28, 480, 50, 552, 110, 552},   {190, 552, 205, 486, 270, 472}, {320, 462, 400, 466, 470, 466}};
	for (int i = 0; i < 6; i++)
		[b curveToPoint:NSMakePoint(C[i][4], C[i][5])
		    controlPoint1:NSMakePoint(C[i][0], C[i][1])
		    controlPoint2:NSMakePoint(C[i][2], C[i][3])];
	for (int i = 5; i >= 0; i--) {
		double ex = i ? C[i - 1][4] : 470, ey = i ? C[i - 1][5] : 112;
		[b curveToPoint:NSMakePoint(940 - ex, ey)
		    controlPoint1:NSMakePoint(940 - C[i][2], C[i][3])
		    controlPoint2:NSMakePoint(940 - C[i][0], C[i][1])];
	}
	[b closePath];
	[[NSColor colorWithWhite:0.19 alpha:1] setFill];
	[b fill];
	[[NSColor colorWithWhite:0.42 alpha:1] setStroke];
	b.lineWidth = 1.5;
	[b stroke];
	for (int s = 0; s < 2; s++) {
		NSBezierPath *ring = [NSBezierPath bezierPathWithOvalInRect:NSMakeRect((s ? 610 : 330) - 46, 330, 92, 92)];
		[[NSColor colorWithWhite:0.11 alpha:1] setFill];
		[ring fill];
		[[NSColor colorWithWhite:0.42 alpha:1] setStroke];
		[ring stroke];
	}
	NSColor *w = [NSColor colorWithWhite:0.95 alpha:1], *g = [NSColor colorWithWhite:0.68 alpha:1];
	for (int i = 0; i < SPOTS; i++) {
		const Spot *p = &P[i];
		NSRect q = NSMakeRect(p->x - p->w / 2, p->y - p->h / 2, p->w, p->h);
		NSString *n = @(p->name);
		[[self color:i] setFill];
		switch (p->shape) {
			case ROUND:
				[[NSBezierPath bezierPathWithOvalInRect:q] fill];
				if (p->w > 40)
					words(n, p->x, p->y - 13, 11, w, 40);
				else
					words(n, p->x, p->y, n.length > 1 ? 11 : 17, w, 34);
				break;
			case BAR:
				[[NSBezierPath bezierPathWithRoundedRect:q xRadius:11 yRadius:11] fill];
				words(n, p->x - p->w / 2 + 20, p->y, 12, w, 30);
				break;
			case ZONE:
				[[NSBezierPath bezierPathWithRoundedRect:q xRadius:16 yRadius:16] fill];
				words(n, p->x, p->y - 14, 12, w, 200);
				break;
			case SMALL:
				[[NSBezierPath bezierPathWithRoundedRect:q xRadius:6.5 yRadius:6.5] fill];
				words(i == 5 ? @"Create" : @"Options", i == 5 ? p->x - 13 - 24 : p->x + 13 + 24, p->y - 19, 10, g, 60);
				break;
			case NONE:
				if (!_alone || strcmp(p->id, "layout")) words(n, p->x, p->y, 12, g, 150);
				break;
			case CROSS: [[NSBezierPath bezierPathWithRoundedRect:q xRadius:6 yRadius:6] fill]; [w setFill]; // then the triangle
			case TICK: {
				static const int D[4][2] = {{0, -1}, {0, 1}, {-1, 0}, {1, 0}};
				const int *d = D[p->name[0] - '0'];
				NSBezierPath *a = [NSBezierPath bezierPath];
				[a moveToPoint:NSMakePoint(p->x + d[0] * 5, p->y + d[1] * 5)];
				[a lineToPoint:NSMakePoint(p->x - d[0] * 3 + d[1] * 6, p->y - d[1] * 3 + d[0] * 6)];
				[a lineToPoint:NSMakePoint(p->x - d[0] * 3 - d[1] * 6, p->y - d[1] * 3 - d[0] * 6)];
				[a closePath];
				[a fill];
				break;
			}
		}
	}
	words(@"+ mouse or trackpad", 610, 456, 11, g, 130);
}
@end

void fillProfiles(NSMenu *m, Keys *k, id target, SEL pick, BOOL shortcuts) {
	[m removeAllItems];
	BOOL own = NO; // the last one was the user's own
	int n = 0;
	for (NSString *p in k.profiles) {
		if (n >= GAME_TOP && (n == GAME_TOP || own != [k isOwn:p])) [m addItem:NSMenuItem.separatorItem];
		own = [k isOwn:p];
		n++;
		NSMenuItem *i = [m addItemWithTitle:[k nameOf:p]
		                             action:pick
		                      keyEquivalent:shortcuts && n < 10 ? [NSString stringWithFormat:@"%d", n] : @""];
		i.target = target;
		i.representedObject = p;
	}
}

@implementation KeysEditor {
	Keys *_k;
	NSWindow *_w;
	NSPopUpButton *_game;
	NSButton *_edit;
	NSSegmentedControl *_seg;
	PadView *_pad;
	NSMutableArray<KeyCap *> *_caps;
	NSMutableSet<NSNumber *> *_down;
	NSButton *_slot[2], *_clear, *_stay, *_inv, *_quick;
	NSTextField *_note, *_mac;
	NSTextField *_who[2], *_speedT[2], *_deadT[2]; // 0 the mouse, 1 the trackpad
	NSSlider *_speed[2], *_dead[2];
	NSSlider *_part[2]; // 0 while aiming, 1 up and down
	NSTextField *_partT[2];
	double _rolled; // when something scrolled last
	BOOL _took;     // this movement of the wheel or of the fingers has been an answer already
	BOOL _fn;       // Fn is down, and nothing else was pressed since
	int _spot, _wait;
	id _mon;                  // _spot: chosen button, _wait: which of its two keys we wait for, -1 if none
	NSStackView *_one, *_all; // the line under the drawing: for one button, and while all of them are asked in a row
	NSTextField *_ask;
	NSButton *_start, *_undo, *_back, *_skip;
	NSArray<NSNumber *> *_row; // the buttons asked in a row, nil if they are not
	int _step, _twice;         // which of them is asked now; a key that already has a button in the row and was pressed once
	NSDictionary *_before;     // the keys as they were before the row, for Undo
}
- (instancetype)initWithKeys:(Keys *)k {
	self = [super init];
	_k = k;
	_spot = _wait = -1;
	return self;
}
- (NSWindow *)window {
	return _w;
}
- (NSString *)act:(int)spot {
	return @(P[spot].id);
}
- (NSString *)brief:(int)spot { // "L3", not "L3 (press the left stick)"
	return [[Keys titleOf:[self act:spot]] componentsSeparatedByString:@" ("][0];
}
- (NSTextField *)text:(NSString *)t {
	NSTextField *l = [NSTextField labelWithString:t];
	l.textColor = NSColor.secondaryLabelColor;
	return l;
}
- (void)show {
	if (!_w) [self build];
	[self sync];
	if (!_w.visible) [_w center];
	[_w makeKeyAndOrderFront:nil];
}
- (void)showKey:(NSString *)action {
	[self show];
	[self rest];
	[self choose:[self spot:action.UTF8String]];
}
- (void)sync {
	if (!_w) return;
	fillProfiles(_game.menu, _k, self, @selector(pick:), NO);
	[_game selectItemAtIndex:[_game indexOfItemWithRepresentedObject:_k.profile]];
	NSArray *names = _k.layouts;
	_seg.segmentCount = names.count;
	for (int i = 0; i < (int)names.count; i++) [_seg setLabel:names[i] forSegment:i];
	_seg.selectedSegment = _k.layout;
	_seg.hidden = names.count < 2;
	[self readMac];
	[self rest];
}
- (void)pick:(NSMenuItem *)i {
	[_k choose:i.representedObject];
}
- (void)more:(NSButton *)b { // what can be done with the list of profiles
	NSMenu *m = [NSMenu new];
	m.autoenablesItems = NO;
	BOOL own = [_k isOwn:_k.profile];
	[m addItemWithTitle:@"New Profile from This One…" action:@selector(add:) keyEquivalent:@""].target = self;
	NSMenuItem *r = [m addItemWithTitle:@"Rename…" action:@selector(rename:) keyEquivalent:@""], *d = [m addItemWithTitle:@"Delete"
	                                                                                                               action:@selector(remove:)
	                                                                                                        keyEquivalent:@""];
	r.target = d.target = self;
	r.enabled = d.enabled = own;
	[m addItem:NSMenuItem.separatorItem];
	[m addItemWithTitle:@"Save to File…" action:@selector(saveFile:) keyEquivalent:@""].target = self;
	[m addItemWithTitle:@"Open from File…" action:@selector(openFile:) keyEquivalent:@""].target = self;
	[m popUpMenuPositioningItem:nil atLocation:NSMakePoint(0, b.bounds.size.height + 4) inView:b];
}
- (void)ask:(NSString *)title name:(NSString *)name button:(NSString *)button then:(void (^)(NSString *))then {
	NSAlert *a = [NSAlert new];
	a.messageText = title;
	NSTextField *f = [NSTextField textFieldWithString:name];
	f.frame = NSMakeRect(0, 0, 240, 24);
	a.accessoryView = f;
	[a addButtonWithTitle:button];
	[a addButtonWithTitle:@"Cancel"];
	a.window.initialFirstResponder = f;
	[a beginSheetModalForWindow:_w
	          completionHandler:^(NSModalResponse r) {
		          NSString *n = [f.stringValue stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
		          if (r == NSAlertFirstButtonReturn && n.length) then(n);
	          }];
}
- (void)add:(id)x {
	Keys *k = _k;
	[self ask:@"New Profile"
	      name:[[k nameOf:k.profile] stringByAppendingString:@" Copy"]
	    button:@"Create"
	      then:^(NSString *n) { [k add:n]; }];
}
- (void)rename:(id)x {
	Keys *k = _k;
	[self ask:@"Rename Profile" name:[k nameOf:k.profile] button:@"Rename" then:^(NSString *n) { [k rename:n]; }];
}
- (void)remove:(id)x {
	NSAlert *a = [NSAlert new];
	a.messageText = [NSString stringWithFormat:@"Delete “%@”?", [_k nameOf:_k.profile]];
	a.informativeText = @"Its keys, mouse and trackpad settings will be lost.";
	[a addButtonWithTitle:@"Delete"].hasDestructiveAction = YES;
	[a addButtonWithTitle:@"Cancel"];
	Keys *k = _k;
	[a beginSheetModalForWindow:_w
	          completionHandler:^(NSModalResponse r) {
		          if (r == NSAlertFirstButtonReturn) [k remove];
	          }];
}
- (void)saveFile:(id)x {
	NSSavePanel *s = [NSSavePanel savePanel];
	s.allowedContentTypes = @[ [UTType typeWithFilenameExtension:KEYS_FILE] ];
	s.nameFieldStringValue = [[[_k nameOf:_k.profile] stringByReplacingOccurrencesOfString:@"/"
	                                                                            withString:@"-"] stringByReplacingOccurrencesOfString:@":"
	                                                                                                                       withString:@"-"];
	s.message = @"Send this file to a friend with ConsoleShift. It holds only the keys, the mouse and the trackpad settings, nothing about "
	            @"your accounts.";
	[s beginSheetModalForWindow:_w
	          completionHandler:^(NSModalResponse r) {
		          if (r == NSModalResponseOK) [self saveTo:s.URL];
	          }];
}
- (void)saveTo:(NSURL *)u {
	NSError *e = nil;
	if ([[_k file] writeToURL:u options:NSDataWritingAtomic error:&e])
		_note.stringValue = [NSString stringWithFormat:@"Saved as “%@”", u.lastPathComponent];
	else
		[self problem:@"Couldn't save the keys" why:e.localizedDescription then:nil];
}
- (void)openFile:(id)x {
	NSOpenPanel *o = [NSOpenPanel openPanel];
	o.allowedContentTypes = @[ [UTType typeWithFilenameExtension:KEYS_FILE], [UTType typeWithFilenameExtension:OLD_KEYS_FILE] ];
	[o beginSheetModalForWindow:_w
	          completionHandler:^(NSModalResponse r) {
		          if (r == NSModalResponseOK) [self open:o.URLs];
	          }];
}
- (void)open:(NSArray<NSURL *> *)files { // one after another
	if (!files.count) return;
	NSArray *rest = [files subarrayWithRange:NSMakeRange(1, files.count - 1)];
	NSString *why = nil;
	NSNumber *size = nil;
	[files[0] getResourceValue:&size forKey:NSURLFileSizeKey error:nil];
	NSDictionary *p = [_k read:size.intValue < 100000 ? [NSData dataWithContentsOfURL:files[0]] : nil problem:&why];
	if (!p)
		return [self problem:[NSString stringWithFormat:@"Couldn't open “%@”", files[0].lastPathComponent]
		                 why:why
		                then:^{ [self open:rest]; }];
	NSAlert *a = [NSAlert new];
	a.messageText = [NSString stringWithFormat:@"Add the keys “%@”?", p[@"name"]];
	a.informativeText = [NSString
	    stringWithFormat:@"They are for %@ and become a new profile. Your own keys stay as they are.", [_k nameOf:p[@"game"]]];
	[a addButtonWithTitle:@"Add"];
	[a addButtonWithTitle:@"Cancel"];
	[a beginSheetModalForWindow:_w
	          completionHandler:^(NSModalResponse r) {
		          if (r == NSAlertFirstButtonReturn) {
			          [self->_k take:p];
			          self->_note.stringValue = [NSString stringWithFormat:@"“%@” is chosen now", [self->_k nameOf:self->_k.profile]];
		          }
		          [self open:rest];
	          }];
}
- (void)problem:(NSString *)what why:(NSString *)why then:(void (^)(void))then {
	NSAlert *a = [NSAlert new];
	a.messageText = what;
	a.informativeText = why ?: @"";
	[a beginSheetModalForWindow:_w
	          completionHandler:^(NSModalResponse r) {
		          if (then) then();
	          }];
}
- (void)turn:(id)x {
	_k.layout = (int)_seg.selectedSegment;
	[self rest];
}
- (void)rest {
	_spot = _wait = -1;
	_row = nil;
	_before = nil;
	[_down removeAllObjects];
	_note.stringValue = @"Click a button on the controller, then press a key or scroll. Press any key to see what it does.";
	[self fill];
}
- (void)build {
	_w = [[NSWindow alloc] initWithContentRect:NSMakeRect(0, 0, 980, 680)
	                                 styleMask:NSWindowStyleMaskTitled | NSWindowStyleMaskClosable
	                                   backing:NSBackingStoreBuffered
	                                     defer:NO];
	_w.title = @"Keyboard and Mouse";
	_w.releasedWhenClosed = NO;
	_w.appearance = [NSAppearance appearanceNamed:NSAppearanceNameDarkAqua];
	_caps = [NSMutableArray new];
	_down = [NSMutableSet new];
	_game = [NSPopUpButton new];
	_edit = [NSButton buttonWithImage:[NSImage imageWithSystemSymbolName:@"ellipsis" accessibilityDescription:@"Edit Profiles"]
	                           target:self
	                           action:@selector(more:)];
	_edit.toolTip = @"New profile, rename, delete, save to a file and open one";
	_seg = [NSSegmentedControl segmentedControlWithLabels:_k.layouts
	                                         trackingMode:NSSegmentSwitchTrackingSelectOne
	                                               target:self
	                                               action:@selector(turn:)];
	NSStackView *top = [NSStackView stackViewWithViews:@[ [NSTextField labelWithString:@"Game"], _game, _edit, _seg ]];
	top.spacing = 8;
	[top setCustomSpacing:24 afterView:_edit];
	__weak KeysEditor *me = self;
	_pad = [[PadView alloc] initWithFrame:NSMakeRect(0, 0, 940, 560 - TOP)];
	_pad.pick = ^(int i) { [me choose:i]; };
	for (int i = 0; i < SPOTS; i++) {
		KeyCap *c = [KeyCap buttonWithTitle:@"" target:self action:@selector(cap:)];
		c.tag = i;
		c.bordered = NO;
		c.refusesFirstResponder = YES;
		[_caps addObject:c];
		[_pad addSubview:c];
	}
	for (int i = 0; i < 2; i++) {
		_slot[i] = [NSButton buttonWithTitle:@"" target:self action:@selector(slot:)];
		_slot[i].tag = i;
		_slot[i].refusesFirstResponder = YES;
		[_slot[i].widthAnchor constraintEqualToConstant:120].active = YES;
	}
	_clear = [NSButton buttonWithTitle:@"Leave Empty" target:self action:@selector(clear:)];
	_stay = [NSButton checkboxWithTitle:@"Press once to hold" target:self action:@selector(stay:)];
	_stay.toolTip = @"One press holds the button, the next one lets it go. Good for aiming on a trackpad";
	_note = [NSTextField labelWithString:@""];
	_start = [NSButton buttonWithTitle:@"Set All Keys" target:self action:@selector(start:)];
	_start.toolTip = @"Goes through all buttons, you only press the keys";
	_undo = [NSButton buttonWithTitle:@"Undo" target:self action:@selector(undo:)];
	_one = [NSStackView stackViewWithViews:@[ _note, _slot[0], _slot[1], _clear, _stay, _undo, _start ]];
	_ask = [NSTextField labelWithString:@""];
	_ask.lineBreakMode = NSLineBreakByTruncatingTail;
	[_ask setContentHuggingPriority:1 forOrientation:NSLayoutConstraintOrientationHorizontal];
	[_ask setContentCompressionResistancePriority:1 forOrientation:NSLayoutConstraintOrientationHorizontal];
	_back = [NSButton buttonWithTitle:@"Back" target:self action:@selector(back:)];
	_skip = [NSButton buttonWithTitle:@"Skip" target:self action:@selector(skip:)];
	[_skip.widthAnchor constraintEqualToConstant:170].active = YES; // the title changes, the buttons must stay where they are
	_all = [NSStackView stackViewWithViews:@[
		_ask, _back, _skip, [NSButton buttonWithTitle:@"Leave Empty" target:self action:@selector(clear:)],
		[NSButton buttonWithTitle:@"Stop" target:self action:@selector(stop:)]
	]];
	[_all.widthAnchor constraintEqualToConstant:940].active = YES;
	for (NSStackView *v in @[ _one, _all ]) {
		v.spacing = 10;
		[v.heightAnchor constraintEqualToConstant:30].active = YES;
		for (NSView *b in v.views)
			if ([b isKindOfClass:NSButton.class]) ((NSButton *)b).refusesFirstResponder = YES; // Space and Return are keys to choose here
	}
	NSMutableArray *rows = [NSMutableArray new];
	NSTextField * (^percent)(void) = ^{
		NSTextField *t = [self text:@""];
		[t.widthAnchor constraintEqualToConstant:44].active = YES;
		return t;
	};
	for (int f = 0; f < 2; f++) {
		_who[f] = [NSTextField labelWithString:f ? @"Trackpad" : @"Mouse"];
		_who[f].toolTip = @"The one you moved last is blue. A Magic Mouse may count as a trackpad";
		_speed[f] = [NSSlider sliderWithValue:log(SPEED) minValue:log(SLOWEST) maxValue:log(FASTEST) target:self action:@selector(slide:)];
		_dead[f] = [NSSlider sliderWithValue:DEAD minValue:0 maxValue:1 target:self action:@selector(slide:)];
		_dead[f].toolTip = @"Raise it if small moves do nothing in the game";
		_part[f] = [NSSlider sliderWithValue:0 minValue:log(SLOWEST) maxValue:log(MOST) target:self action:@selector(slide:)];
		for (NSSlider *s in @[ _speed[f], _dead[f], _part[f] ]) [s.widthAnchor constraintEqualToConstant:185].active = YES;
		_speedT[f] = percent();
		_deadT[f] = percent();
		_partT[f] = percent();
		[rows addObject:@[
			_who[f], [NSTextField labelWithString:@"Speed"], _speed[f], _speedT[f], [NSTextField labelWithString:@"Smallest move"],
			_dead[f], _deadT[f]
		]];
	}
	_inv = [NSButton checkboxWithTitle:@"Invert up and down" target:self action:@selector(slide:)];
	_part[0].toolTip = @"How much of the speed is left while L2 is held. Not in a car: L2 is the brake there";
	_part[1].toolTip = @"The speed up and down, compared with the one to the sides";
	_quick = [NSButton checkboxWithTitle:@"Quicker mouse" target:self action:@selector(slide:)];
	_quick.toolTip = @"The camera stops about 15 ms sooner. For a mouse that sends 500 or more reports a second";
	NSButton *mac = [NSButton buttonWithTitle:@"Trackpad in macOS…" target:self action:@selector(mac:)];
	mac.toolTip = @"Opens System Settings: tracking speed, tap to click and right click work in the game too";
	_mac = [self text:@""];
	NSGridView *g = [NSGridView gridViewWithViews:@[
		[rows[0] arrayByAddingObject:_quick], [rows[1] arrayByAddingObject:mac],
		@[
			[NSTextField labelWithString:@"Both"], [NSTextField labelWithString:@"While aiming"], _part[0], _partT[0],
			[NSTextField labelWithString:@"Up and down"], _part[1], _partT[1], _inv
		]
	]];
	g.rowSpacing = 6;
	g.columnSpacing = 8;
	g.rowAlignment = NSGridRowAlignmentFirstBaseline;
	for (int c = 0; c < 7; c += 3) [g columnAtIndex:c].trailingPadding = 14;
	NSView *gap = [NSView new];
	[gap setContentHuggingPriority:1 forOrientation:NSLayoutConstraintOrientationHorizontal];
	NSButton *all = [NSButton buttonWithTitle:@"Reset Everything…" target:self action:@selector(resetAll:)];
	all.toolTip = @"The keys of all games and all settings for the keyboard, mouse and trackpad, as on the first start";
	NSStackView *m = [NSStackView stackViewWithViews:@[
		_mac, gap, all, [NSButton buttonWithTitle:@"Reset This Layout" target:self action:@selector(reset:)],
		[NSButton buttonWithTitle:@"Done" target:self action:@selector(done:)]
	]];
	m.spacing = 8;
	[m.widthAnchor constraintEqualToConstant:940].active = YES;
	NSStackView *s = [NSStackView stackViewWithViews:@[ top, _pad, _one, _all, g, m ]];
	s.orientation = NSUserInterfaceLayoutOrientationVertical;
	s.alignment = NSLayoutAttributeCenterX;
	s.spacing = 10;
	NSView *box = [NSView new];
	s.translatesAutoresizingMaskIntoConstraints = NO;
	[box addSubview:s];
	[NSLayoutConstraint activateConstraints:@[
		[s.topAnchor constraintEqualToAnchor:box.topAnchor constant:14],
		[box.bottomAnchor constraintEqualToAnchor:s.bottomAnchor constant:16],
		[s.leadingAnchor constraintEqualToAnchor:box.leadingAnchor constant:20],
		[box.trailingAnchor constraintEqualToAnchor:s.trailingAnchor constant:20], [_pad.widthAnchor constraintEqualToConstant:940],
		[_pad.heightAnchor constraintEqualToConstant:560 - TOP], [s.widthAnchor constraintEqualToConstant:940]
	]];
	[self sync];
	_w.contentView = box;
	[_w setContentSize:box.fittingSize];
	_w.acceptsMouseMovedEvents = YES;
	_mon = [NSEvent
	    addLocalMonitorForEventsMatchingMask:NSEventMaskMouseMoved | NSEventMaskKeyDown | NSEventMaskKeyUp | NSEventMaskFlagsChanged |
	                                         NSEventMaskLeftMouseDown | NSEventMaskRightMouseDown | NSEventMaskRightMouseUp |
	                                         NSEventMaskOtherMouseDown | NSEventMaskOtherMouseUp | NSEventMaskScrollWheel
	                                 handler:^NSEvent *(NSEvent *e) { return [me event:e] ? nil : e; }];
	[NSNotificationCenter.defaultCenter addObserverForName:NSWindowDidResignKeyNotification
	                                                object:_w
	                                                 queue:nil
	                                            usingBlock:^(NSNotification *n) { [me away]; }];
	[NSNotificationCenter.defaultCenter addObserverForName:NSWindowDidBecomeKeyNotification // maybe back from System Settings
	                                                object:_w
	                                                 queue:nil
	                                            usingBlock:^(NSNotification *n) { [me readMac]; }];
}
- (void)readMac {
	_mac.stringValue = trackpadNow();
}
- (void)fill {
	int l = (int)_seg.selectedSegment;
	NSMutableIndexSet *lit = [NSMutableIndexSet new];
	for (int i = 0; i < SPOTS; i++) {
		KeyCap *c = _caps[i];
		c.hidden = !strcmp(P[i].id, "layout") && _k.layouts.count < 2;
		int a = [_k code:[self act:i] slot:0 layout:l], b = [_k code:[self act:i] slot:1 layout:l];
		NSString *one = a >= 0 ? [Keys shortOf:a] : nil, *two = b >= 0 ? [Keys shortOf:b] : nil, *all = one && two ? [NSString stringWithFormat:@"%@ / %@", one, two] : one ?: two;
		c.waits = i == _spot && _wait >= 0;
		c.chosen = i == _spot;
		c.empty = !all;
		c.stays = all && [_k stays:[self act:i] layout:l];
		c.lit = (a >= 0 && [_down containsObject:@(a)]) || (b >= 0 && [_down containsObject:@(b)]);
		if (c.lit) [lit addIndex:i];
		c.title = c.waits ? @"Press…" : all ?: @"–";
		c.toolTip = [NSString stringWithFormat:@"%@: %@", [Keys titleOf:[self act:i]],
		                                       one && two ? [NSString stringWithFormat:@"%@ or %@", [Keys nameOf:a], [Keys nameOf:b]]
		                                       : all      ? [Keys nameOf:a >= 0 ? a : b]
		                                                  : @"no key"];
		if (c.stays) c.toolTip = [c.toolTip stringByAppendingString:@", one press holds it"];
		c.accessibilityLabel = c.toolTip;
		double w = MIN(
		    MAX(ceil([c.title sizeWithAttributes:@{NSFontAttributeName : [NSFont systemFontOfSize:11 weight:NSFontWeightMedium]}].width) +
		            14,
		        24),
		    P[i].kw);
		c.frame = NSMakeRect(P[i].al < 0 ? P[i].kx - w : P[i].al ? P[i].kx : P[i].kx - w / 2, P[i].ky - 10 - TOP, w, 20);
		c.needsDisplay = YES;
	}
	_pad.chosen = _spot;
	_pad.waits = _wait >= 0;
	_pad.alone = _k.layouts.count < 2;
	_pad.lit = lit;
	_pad.needsDisplay = YES;
	for (int i = 0; i < 2; i++) {
		int c = _spot < 0 ? -1 : [_k code:[self act:_spot] slot:i layout:l];
		_slot[i].hidden = _spot < 0;
		_slot[i].title = i == _wait ? @"Press a key…" : c >= 0 ? [Keys nameOf:c] : i ? @"Second key" : @"Key";
		_slot[i].contentTintColor = i == _wait ? NSColor.systemOrangeColor : c < 0 ? NSColor.tertiaryLabelColor : nil;
	}
	_clear.hidden = _wait < 0;
	_stay.hidden = _spot < 0 || !strcmp(P[_spot].id, "layout");
	_stay.state = !_stay.hidden && [_k stays:[self act:_spot] layout:l];
	_one.hidden = _row != nil;
	_all.hidden = !_row;
	_start.hidden = _spot >= 0;
	_undo.hidden = !_before;
	if (_row) {
		int a = [_k code:[self act:_spot] slot:0 layout:l], b = [_k code:[self act:_spot] slot:1 layout:l];
		_back.enabled = _step > 0;
		_skip.title = a >= 0 && b >= 0   ? [NSString stringWithFormat:@"Keep %@ / %@", [Keys shortOf:a], [Keys shortOf:b]]
		              : a >= 0 || b >= 0 ? [@"Keep " stringByAppendingString:[Keys nameOf:a >= 0 ? a : b]]
		                                 : @"Skip";
	}
	for (int f = 0; f < 2; f++) {
		double v = f ? _k.trackSpeed : _k.speed, d = f ? _k.trackDead : _k.dead;
		_speed[f].doubleValue = log(v); // by its logarithm, or everything below 200% would be in the first tenth of the slider
		_dead[f].doubleValue = d;
		_speedT[f].stringValue = [NSString stringWithFormat:@"%.0f%%", v * 100];
		_deadT[f].stringValue = [NSString stringWithFormat:@"%.0f%%", d * 100];
	}
	for (int i = 0; i < 2; i++) {
		double v = i ? _k.upSpeed : _k.aimSpeed;
		_part[i].doubleValue = log(v);
		_partT[i].stringValue = [NSString stringWithFormat:@"%.0f%%", v * 100];
	}
	[self tellWho];
	_inv.state = _k.invert;
	_quick.state = _k.quick;
}
- (void)tellWho {
	for (int f = 0; f < 2; f++) _who[f].textColor = f == _k.finger ? NSColor.controlAccentColor : NSColor.labelColor;
}
- (void)away { // another window is in front: the row and its Undo wait, everything else is cancelled
	if (!_row && !_before) return [self rest];
	[_down removeAllObjects];
	[self fill];
}
- (void)choose:(int)spot { // a button was clicked
	if (!_row) return [self ask:spot slot:0];
	NSUInteger n = [_row indexOfObject:@(spot)];
	if (n != NSNotFound) [self step:(int)n];
}

#pragma mark All buttons in a row

- (int)spot:(const char *)act {
	for (int i = 0; i < SPOTS; i++)
		if (!strcmp(P[i].id, act)) return i;
	return -1;
}
- (void)start:(id)x {
	int l = (int)_seg.selectedSegment;
	BOOL look = NO; // the mouse looks around, so the right stick is asked for only where it has keys already
	for (NSString *a in @[ @"ru", @"rd", @"rl", @"rr" ]) look |= [_k code:a slot:0 layout:l] >= 0 || [_k code:a slot:1 layout:l] >= 0;
	NSMutableArray *row = [NSMutableArray new];
	for (int i = 0; i < (int)(sizeof ROW / sizeof *ROW); i++) {
		int s = [self spot:ROW[i]];
		if ((P[s].shape == TICK && ROW[i][0] == 'r' && !look) || (!strcmp(ROW[i], "layout") && _k.layouts.count < 2)) continue;
		[row addObject:@(s)];
	}
	[self rest];
	_before = [_k keysOf:l];
	_row = row;
	[self step:0];
}
- (void)step:(int)n {
	if (n >= (int)_row.count) return [self finish:@"All done"];
	_step = n;
	_twice = -1;
	_spot = _row[n].intValue;
	_wait = 0;
	[_down removeAllObjects];
	_ask.stringValue = [NSString
	    stringWithFormat:@"%d of %d.  %@: press a key or scroll, or click the button for LMB", n + 1, (int)_row.count, [self brief:_spot]];
	[self fill];
}
- (void)takeInRow:(int)code {
	int l = (int)_seg.selectedSegment;
	NSString *a = [self act:_spot];
	for (int i = 0; i < _step && code >= 0 && code != _twice; i++) { // do not take a key back without asking
		NSString *b = [self act:_row[i].intValue];
		if ([_k code:b slot:0 layout:l] != code && [_k code:b slot:1 layout:l] != code) continue;
		_twice = code;
		_ask.stringValue = [NSString stringWithFormat:@"%@ is already %@. Press it again to move it here, or press another key",
		                                              [Keys nameOf:code], [Keys titleOf:b]];
		return;
	}
	[_k set:code action:a slot:0 layout:l];
	if (code < 0) [_k set:-1 action:a slot:1 layout:l];
	[self step:_step + 1];
}
- (void)finish:(NSString *)how {
	int l = (int)_seg.selectedSegment, changed = 0;
	NSMutableArray *lost = [NSMutableArray new];
	NSDictionary *now = [_k keysOf:l];
	int (^code)(NSDictionary *, NSString *, int) = ^(NSDictionary *d, NSString *a, int i) {
		NSArray *v = d[a];
		return i < (int)v.count ? [v[i] intValue] : -1;
	};
	for (NSString *a in Keys.actions) {
		int w = code(_before, a, 0), v = code(_before, a, 1), i = code(now, a, 0), j = code(now, a, 1);
		changed += w != i || v != j;
		if ((w >= 0 || v >= 0) && i < 0 && j < 0) [lost addObject:[Keys titleOf:a]];
	}
	_row = nil;
	_spot = _wait = -1;
	if (!changed) _before = nil;
	NSString *names = [[lost subarrayWithRange:NSMakeRange(0, MIN(lost.count, 3))] componentsJoinedByString:@", "];
	if (lost.count > 3) names = [names stringByAppendingFormat:@" and %lu more", lost.count - 3];
	_note.stringValue = !changed ? [how stringByAppendingString:@". Nothing changed"]
	                             : [NSString stringWithFormat:@"%@. %d button%s changed%@", how, changed, changed > 1 ? "s" : "",
	                                                          lost.count ? [@", no key now: " stringByAppendingString:names] : @""];
	[self fill];
}
- (void)back:(id)x {
	if (_step > 0) [self step:_step - 1];
}
- (void)skip:(id)x {
	[self step:_step + 1];
}
- (void)stop:(id)x {
	[self finish:@"Stopped"];
}
- (void)undo:(id)x {
	[_k putKeys:_before layout:(int)_seg.selectedSegment];
	[self rest];
	_note.stringValue = @"The keys are back as they were";
}

#pragma mark One button

- (void)ask:(int)spot slot:(int)i {
	_before = nil;
	_spot = spot;
	_wait = i;
	[_down removeAllObjects];
	_note.stringValue = [NSString stringWithFormat:@"%@: press a key or scroll, or click it again for Left Click", [self brief:spot]];
	[self fill];
}
- (void)cap:(NSButton *)b {
	[self choose:(int)b.tag];
}
- (void)slot:(NSButton *)b {
	[self ask:_spot slot:(int)b.tag];
}
- (void)take:(int)code {
	if (_row) return [self takeInRow:code];
	NSString *a = [self act:_spot], *from = [_k set:code action:a slot:_wait layout:(int)_seg.selectedSegment];
	_wait = -1;
	_note.stringValue = code < 0 ? [Keys titleOf:a]
	                    : from && ![from isEqual:a]
	                        ? [NSString
	                              stringWithFormat:@"%@ is now %@, no longer %@", [Keys nameOf:code], [Keys titleOf:a], [Keys titleOf:from]]
	                        : [NSString stringWithFormat:@"%@ is now %@", [Keys nameOf:code], [Keys titleOf:a]];
	if (code >= 0 && [a isEqual:@"mic"])
		_note.stringValue = [_note.stringValue stringByAppendingString:@", also in other games. You are heard while it is down"];
	[self fill];
}
- (void)light:(int)code on:(BOOL)d {
	if (d)
		[_down addObject:@(code)];
	else
		[_down removeObject:@(code)];
	[self fill];
}
- (BOOL)event:(NSEvent *)e { // YES: event consumed
	if (e.window != _w || _w.attachedSheet) return NO;
	BOOL w = _wait >= 0, cmd = (e.modifierFlags & NSEventModifierFlagCommand) != 0;
	switch (e.type) {
		case NSEventTypeMouseMoved:
			[_k notice:e];
			[self tellWho];
			return NO;
		case NSEventTypeKeyDown:
			if (cmd) return NO;
			_fn = NO;
			if (e.isARepeat) return YES;
			if (w)
				[self take:e.keyCode];
			else
				[self light:e.keyCode on:YES];
			return YES;
		case NSEventTypeKeyUp: [self light:e.keyCode on:NO]; return !cmd;
		case NSEventTypeFlagsChanged: {
			BOOL d = NO;
			int c = [Keys modifier:e down:&d];
			if (w && e.keyCode == 57)
				(_row ? _ask : _note).stringValue = @"Caps Lock can't be a key: macOS does not tell when it is let go";
			if (c < 0) return NO;
			if (w && c == 63) { // maybe only the beginning of Fn with F5, so it counts when it is let go
				if (!d && _fn) [self take:c];
				_fn = d;
			} else if (w && d && !cmd) // with Command it is a shortcut, for example a screenshot
				[self take:c];
			else
				[self light:c on:d && !w];
			return YES;
		}
		case NSEventTypeRightMouseDown:
		case NSEventTypeOtherMouseDown:
			if (w)
				[self take:[Keys mouse:e]];
			else
				[self light:[Keys mouse:e] on:YES];
			return YES;
		case NSEventTypeRightMouseUp:
		case NSEventTypeOtherMouseUp: [self light:[Keys mouse:e] on:NO]; return YES;
		case NSEventTypeLeftMouseDown: {
			NSView *h = [_w.contentView.superview hitTest:e.locationInWindow];
			int s = h == _pad                        ? [_pad spotAt:[_pad convertPoint:e.locationInWindow fromView:nil]]
			        : [h isKindOfClass:KeyCap.class] ? (int)h.tag
			                                         : -1;
			if (!w) {
				if (_spot >= 0 && h == _pad && s < 0) [self rest]; // done with this button, so Set All Keys is there again
				return NO;
			}
			if (s == _spot || h == _slot[_wait]) {
				[self take:MOUSE_CODE];
				return YES;
			}
			if (!_row && s < 0 && h != _clear && h != _stay && h != _slot[!_wait]) [self rest]; // a click elsewhere cancels waiting
			return NO;
		}
		case NSEventTypeScrollWheel: {
			// One movement is one answer, or the next button in the row would get the same key at once
			double now = NSProcessInfo.processInfo.systemUptime;
			if (now - _rolled > 0.4 || (e.phase & (NSEventPhaseBegan | NSEventPhaseMayBegin))) _took = NO;
			_rolled = now;
			int c = [_k wheel:e];
			if (c < 0) return YES;
			if (!w) {
				[self light:c on:YES];
				dispatch_after(dispatch_time(DISPATCH_TIME_NOW, 0.25 * NSEC_PER_SEC), dispatch_get_main_queue(),
				               ^{ [self light:c on:NO]; });
			} else if (!_took)
				[self take:c];
			_took = YES;
			return YES;
		}
		default: return NO;
	}
}
- (void)clear:(id)x {
	if (_wait >= 0) [self take:-1];
}
- (void)stay:(id)x {
	[_k stay:_stay.state action:[self act:_spot] layout:(int)_seg.selectedSegment];
	[self fill];
}
- (void)slide:(id)x {
	double (^times)(NSSlider *) = ^(NSSlider *s) { // one point of the slider is 3%, so 100% would be hard to find again
		double v = round(exp(s.doubleValue) * 100) / 100;
		return fabs(v - 1) < 0.05 ? 1.0 : v;
	};
	for (int f = 0; f < 2; f++) {
		if (x == _speed[f]) [_k setValue:@(times(x)) forKey:f ? @"trackSpeed" : @"speed"];
		if (x == _dead[f]) [_k setValue:@(round(_dead[f].doubleValue * 100) / 100) forKey:f ? @"trackDead" : @"dead"];
		if (x == _part[f]) [_k setValue:@(times(x)) forKey:f ? @"upSpeed" : @"aimSpeed"];
	}
	_k.invert = _inv.state;
	_k.quick = _quick.state;
	[self fill];
}
- (void)mac:(id)x {
	openTrackpad();
}
- (void)reset:(id)x {
	[_k reset:(int)_seg.selectedSegment];
	[self rest];
	_note.stringValue = [NSString stringWithFormat:@"%@ is back to the ready-made keys", _k.title];
}
- (void)resetAll:(id)x {
	int own = 0;
	NSString *name = nil;
	for (NSString *p in _k.profiles)
		if ([_k isOwn:p]) own++, name = [_k nameOf:p];
	NSString *lost = own == 1
	                     ? [NSString stringWithFormat:@"Your own profile “%@” will be deleted. To keep it, save it to a file first. ", name]
	                 : own > 1
	                     ? [NSString stringWithFormat:@"Your %d own profiles will be deleted. To keep one, save it to a file first. ", own]
	                     : @"";
	NSAlert *a = [NSAlert new];
	a.messageText = @"Reset the keys and settings of all games?";
	a.informativeText = [NSString
	    stringWithFormat:@"All games get their ready-made keys back, and all settings for the keyboard, mouse and trackpad "
	                     @"start over. %@This can't be undone.",
	                     lost];
	[a addButtonWithTitle:@"Reset Everything"].hasDestructiveAction = YES;
	[a addButtonWithTitle:@"Cancel"];
	[a beginSheetModalForWindow:_w
	          completionHandler:^(NSModalResponse r) {
		          if (r != NSAlertFirstButtonReturn) return;
		          [self->_k resetAll];
		          self->_note.stringValue = @"All games have their ready-made keys and settings again";
	          }];
}
- (void)done:(id)x {
	[_w orderOut:nil];
}
@end
