#import "Keys.h"
#import "Games.h"
#import "Log.h"
#import "Moves.h"
#import <QuartzCore/QuartzCore.h>

enum { BTN, L2, R2, LEFT, RIGHT, WALK, LAYOUT, TALK };
static const struct {
	const char *id, *title;
	int kind;
	uint32_t bit;
} A[] = {
    {"lu", "Move Forward", LEFT, 0},
    {"ld", "Move Back", LEFT, 1},
    {"ll", "Move Left", LEFT, 2},
    {"lr", "Move Right", LEFT, 3},
    {"walk", "Walk Slowly", WALK, 0},
    {"ru", "Look Up", RIGHT, 0},
    {"rd", "Look Down", RIGHT, 1},
    {"rl", "Look Left", RIGHT, 2},
    {"rr", "Look Right", RIGHT, 3},
    {"layout", "Switch Layout", LAYOUT, 0},
    {"du", "D-pad Up", BTN, CHIAKI_CONTROLLER_BUTTON_DPAD_UP},
    {"dd", "D-pad Down", BTN, CHIAKI_CONTROLLER_BUTTON_DPAD_DOWN},
    {"dl", "D-pad Left", BTN, CHIAKI_CONTROLLER_BUTTON_DPAD_LEFT},
    {"dr", "D-pad Right", BTN, CHIAKI_CONTROLLER_BUTTON_DPAD_RIGHT},
    {"x", "✕  Cross", BTN, CHIAKI_CONTROLLER_BUTTON_CROSS},
    {"o", "○  Circle", BTN, CHIAKI_CONTROLLER_BUTTON_MOON},
    {"sq", "□  Square", BTN, CHIAKI_CONTROLLER_BUTTON_BOX},
    {"tr", "△  Triangle", BTN, CHIAKI_CONTROLLER_BUTTON_PYRAMID},
    {"l1", "L1", BTN, CHIAKI_CONTROLLER_BUTTON_L1},
    {"r1", "R1", BTN, CHIAKI_CONTROLLER_BUTTON_R1},
    {"l2", "L2", L2, 0},
    {"r2", "R2", R2, 0},
    {"l3", "L3 (press the left stick)", BTN, CHIAKI_CONTROLLER_BUTTON_L3},
    {"r3", "R3 (press the right stick)", BTN, CHIAKI_CONTROLLER_BUTTON_R3},
    {"opt", "Options", BTN, CHIAKI_CONTROLLER_BUTTON_OPTIONS},
    {"create", "Create", BTN, CHIAKI_CONTROLLER_BUTTON_SHARE},
    {"touch", "Touchpad", BTN, CHIAKI_CONTROLLER_BUTTON_TOUCHPAD},
    {"ps", "PS", BTN, CHIAKI_CONTROLLER_BUTTON_PS},
    {"mic", "Talk in Voice Chat", TALK, 0}, // has no key until the user gives it one: nobody should be heard by surprise
};
#define N ((int)(sizeof A / sizeof *A))
#define TALKING @"mic"
#define CODES 1040
#define HOLD 0.05   // shortest press, s: a trackpad tap lasts an instant and the game could miss it
#define GAP 0.035   // shortest pause between two presses, s: a little more than one frame of a game at 30 fps
#define WAIT 2      // presses that wait for their turn; more would go on after the fingers have stopped
#define NOTCHES 4   // the same for a wheel: its notches are felt and counted, and turning back drops them
#define FULL 1600.0 // points per second that push the stick all the way (speed 1)

// Added to every ready-made layout, unless the game uses the action or the key itself
#define USUAL "du ↑, dd ↓, dl ←, dr →, opt Esc P, create B, touch V M, layout T"
// The two layouts of version 0.9.0, to tell changed keys from untouched ones
static const char *FIRST[] = {
    "lu W, ld S, ll A, lr D, walk Z, r2 LeftClick, l2 RightClick LeftOption, sq Space, l1 Tab, r1 Q, l3 X, r3 C MiddleClick, dr E →, "
    "o R Backspace, x LeftShift Return, tr F",
    "r2 W, l2 S, ll A, lr D, r1 Space, l1 LeftClick RightClick, sq X, l3 E, r3 C MiddleClick, dl Q ←, dr H →, o R Backspace, "
    "x LeftShift Return, tr F"};

#define FN 63

#define FEEL @[ @"speed", @"dead", @"invert", @"quick", @"trackspeed", @"trackdead", @"aimspeed", @"upspeed" ] // in a profile and in a file

typedef NSMutableDictionary<NSString *, NSArray<NSNumber *> *> Map; // action id: one or two key codes, -1 if empty

static const Game *game(NSString *id) {
	for (int i = 0; i < GAME_COUNT; i++)
		if ([id isEqual:@(GAMES[i].id)]) return &GAMES[i];
	return NULL;
}

@implementation Keys {
	NSMutableDictionary<NSString *, NSMutableDictionary *> *_all; // profile id: what differs from the ready-made one
	NSMutableArray<Map *> *_map;                                  // layouts of the chosen profile
	BOOL _held[CODES], _down[CODES];                              // what the key does; what the game gets
	int _more[CODES];                                             // presses the game has not got yet
	double _next[CODES];                                          // when the game may get the next change
	int _gen[CODES];
	BOOL _stay[2][N], _on[N]; // actions that one press holds, by layout; which of them are held now
	int _talk[2];             // the keys for talking, see addTalk
	BOOL _aims, _talks;
	int _meant; // the key pressed after Command, so its repeats are a shortcut as well
	Slide _slide;
	Moves _moves[2]; // of the mouse, of the trackpad
	int _reports[2];
	dispatch_source_t _tick;
	float _rx, _ry;
}
static int place(NSString *a) {
	for (int i = 0; i < N; i++)
		if ([a isEqual:@(A[i].id)]) return i;
	return 0;
}
+ (NSArray *)actions {
	NSMutableArray *a = [NSMutableArray new];
	for (int i = 0; i < N; i++) [a addObject:@(A[i].id)];
	return a;
}
+ (NSString *)titleOf:(NSString *)x {
	for (int i = 0; i < N; i++)
		if ([x isEqual:@(A[i].id)]) return @(A[i].title);
	return x;
}
+ (NSString *)nameOf:(int)c {
	if (c == 1000) return @"Left Click";
	if (c == 1001) return @"Right Click";
	if (c == 1002) return @"Middle Click";
	if (c >= WHEEL_CODE && c < WHEEL_CODE + 4) return @[ @"Scroll Up", @"Scroll Down", @"Scroll Left", @"Scroll Right" ][c - WHEEL_CODE];
	if (c > 1002) return [NSString stringWithFormat:@"Mouse %d", c - 999];
	return c < 0 ? @"" : [self names][@(c)] ?: [NSString stringWithFormat:@"Key %d", c];
}
+ (NSDictionary<NSNumber *, NSString *> *)names { // codes do not depend on the language: W works in any keyboard layout
	static NSDictionary *names;
	if (!names) {
		NSMutableDictionary *d = [NSMutableDictionary new];
		const char *row[] = {"0A",
		                     "1S",
		                     "2D",
		                     "3F",
		                     "4H",
		                     "5G",
		                     "6Z",
		                     "7X",
		                     "8C",
		                     "9V",
		                     "11B",
		                     "12Q",
		                     "13W",
		                     "14E",
		                     "15R",
		                     "16Y",
		                     "17T",
		                     "18\u200b1",
		                     "19\u200b2",
		                     "20\u200b3",
		                     "21\u200b4",
		                     "22\u200b6",
		                     "23\u200b5",
		                     "24=",
		                     "25\u200b9",
		                     "26\u200b7",
		                     "27-",
		                     "28\u200b8",
		                     "29\u200b0",
		                     "30]",
		                     "31O",
		                     "32U",
		                     "33[",
		                     "34I",
		                     "35P",
		                     "36Return",
		                     "37L",
		                     "38J",
		                     "39'",
		                     "40K",
		                     "41;",
		                     "42\\",
		                     "43,",
		                     "44/",
		                     "45N",
		                     "46M",
		                     "47.",
		                     "48Tab",
		                     "49Space",
		                     "50`",
		                     "51Backspace",
		                     "53Esc",
		                     "56Left Shift",
		                     "58Left Option",
		                     "59Left Control",
		                     "60Right Shift",
		                     "61Right Option",
		                     "62Right Control",
		                     "63Fn",
		                     "65Num .",
		                     "67Num *",
		                     "69Num +",
		                     "71Num Clear",
		                     "75Num /",
		                     "76Num Enter",
		                     "78Num -",
		                     "81Num =",
		                     "82Num 0",
		                     "83Num 1",
		                     "84Num 2",
		                     "85Num 3",
		                     "86Num 4",
		                     "87Num 5",
		                     "88Num 6",
		                     "89Num 7",
		                     "91Num 8",
		                     "92Num 9",
		                     "96F5",
		                     "97F6",
		                     "98F7",
		                     "99F3",
		                     "100F8",
		                     "101F9",
		                     "103F11",
		                     "109F10",
		                     "111F12",
		                     "115Home",
		                     "116Page Up",
		                     "117Delete",
		                     "118F4",
		                     "119End",
		                     "120F2",
		                     "121Page Down",
		                     "122F1",
		                     "123←",
		                     "124→",
		                     "125↓",
		                     "126↑",
		                     "10§"};
		for (size_t i = 0; i < sizeof row / sizeof *row; i++) {
			char *e;
			long k = strtol(row[i], &e, 10);
			d[@(k)] = [@(e) stringByReplacingOccurrencesOfString:@"\u200b" withString:@""];
		}
		names = d;
	}
	return names;
}
+ (int)codeOf:(NSString *)name { // a name without spaces, as in Games.m
	static NSMutableDictionary<NSString *, NSNumber *> *codes;
	if (!codes) {
		codes = [NSMutableDictionary new];
		NSArray *all = [[self names].allKeys arrayByAddingObjectsFromArray:@[ @1000, @1001, @1002, @1032, @1033, @1034, @1035 ]];
		for (NSNumber *c in all) codes[[[self nameOf:c.intValue] stringByReplacingOccurrencesOfString:@" " withString:@""]] = c;
	}
	return codes[name] ? codes[name].intValue : -1;
}
+ (void)read:(const char *)keys into:(Map *)m {
	NSMutableSet *used = [NSMutableSet new];
	for (NSArray *v in m.allValues) [used addObjectsFromArray:v];
	for (NSString *part in [@(keys) componentsSeparatedByString:@","]) {
		NSArray<NSString *> *w = [[part stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceCharacterSet]
		    componentsSeparatedByString:@" "];
		if (w.count < 2 || m[w[0]]) continue;
		NSMutableArray *v = [NSMutableArray new];
		for (NSString *k in [w subarrayWithRange:NSMakeRange(1, w.count - 1)]) {
			NSNumber *c = @([self codeOf:k]);
			if (c.intValue < 0) LogLine(@"unknown key %@ for %@", k, w[0]);
			if (c.intValue >= 0 && v.count < 2 && ![used containsObject:c]) [v addObject:c];
		}
		if (v.count) m[w[0]] = v;
	}
}
+ (Map *)defaults:(const Game *)g layout:(int)l {
	Map *m = [Map new];
	[self read:g->layout[l].keys into:m];
	[self read:USUAL into:m];
	if (!g->layout[1].keys) [m removeObjectForKey:@"layout"]; // nothing to switch to
	return m;
}
+ (NSString *)shortOf:(int)c { // for the drawing: there is little room
	static NSDictionary *d;
	if (!d)
		d = @{
			@1000 : @"LMB",
			@1001 : @"RMB",
			@1002 : @"MMB",
			@1032 : @"Scroll ↑",
			@1033 : @"Scroll ↓",
			@1034 : @"Scroll ←",
			@1035 : @"Scroll →",
			@56 : @"L Shift",
			@60 : @"R Shift",
			@58 : @"L Option",
			@61 : @"R Option",
			@59 : @"L Ctrl",
			@62 : @"R Ctrl",
			@51 : @"⌫",
			@36 : @"↩",
			@76 : @"Num ↩",
			@116 : @"PgUp",
			@121 : @"PgDn"
		};
	return d[@(c)] ?: [self nameOf:c];
}
+ (int)mouse:(NSEvent *)e { // left and right by event type, the others by number
	switch (e.type) {
		case NSEventTypeLeftMouseDown:
		case NSEventTypeLeftMouseUp: return MOUSE_CODE;
		case NSEventTypeRightMouseDown:
		case NSEventTypeRightMouseUp: return MOUSE_CODE + 1;
		default: return MOUSE_CODE + MIN(MAX((int)e.buttonNumber, 2), 31);
	}
}
static const struct {
	int code;
	NSUInteger bit;
} M[] = {{56, 0x2}, {60, 0x4}, {59, 0x1}, {62, 0x2000}, {58, 0x20}, {61, 0x40}, {FN, NSEventModifierFlagFunction}};
#define MODS ((int)(sizeof M / sizeof *M))
+ (int)modifier:(NSEvent *)e down:(BOOL *)d { // left and right Shift, Control and Option have their own bits
	for (int i = 0; i < MODS; i++)
		if (M[i].code == e.keyCode) {
			*d = (e.modifierFlags & M[i].bit) != 0;
			return e.keyCode;
		}
	return -1;
}

- (instancetype)init {
	self = [super init];
	_meant = -1;
	NSUserDefaults *u = NSUserDefaults.standardUserDefaults;
	_all = [NSMutableDictionary new];
	NSDictionary *saved = [u dictionaryForKey:@"profiles"];
	for (NSString *p in saved) { // damaged settings must not keep the app from starting
		NSDictionary *d = saved[p];
		if (![d isKindOfClass:NSDictionary.class]) continue;
		BOOL own = [d[@"name"] isKindOfClass:NSString.class] && [d[@"game"] isKindOfClass:NSString.class] && game(d[@"game"]);
		if (own || game(p)) _all[p] = [d mutableCopy];
	}
	NSArray *talk = [u arrayForKey:@"talk"];
	for (int i = 0; i < 2; i++) {
		id c = i < (int)talk.count ? talk[i] : nil;
		_talk[i] = [c isKindOfClass:NSNumber.class] && [c intValue] >= 0 && [c intValue] < CODES ? [c intValue] : -1;
	}
	NSString *p = [u stringForKey:@"profile"];
	if (!p || !(game(p) || _all[p])) p = @(GAMES[0].id);
	[self load:[self moveOld] ?: p];
	return self;
}
- (NSString *)moveOld { // keys changed in version 0.9.0, which had no profiles, become a profile of their own
	NSUserDefaults *u = NSUserDefaults.standardUserDefaults;
	NSArray *old = [u arrayForKey:@"keys"];
	if (!old) return nil;
	[u removeObjectForKey:@"keys"];
	NSMutableArray *maps = [NSMutableArray new];
	BOOL changed = NO;
	for (int l = 0; l < 2; l++) {
		Map *was = [Map new], *now = l < (int)old.count ? [self clean:old[l]] : nil;
		[Keys read:FIRST[l] into:was];
		[Keys read:USUAL into:was];
		[maps addObject:now ?: was];
		for (NSString *a in Keys.actions)
			for (int i = 0; now && i < 2; i++)
				if (at(was, a, i) != at(now, a, i)) changed = YES;
	}
	if (!changed) return nil;
	NSString *p = NSUUID.UUID.UUIDString;
	_all[p] = [@{@"name" : @"My Keys", @"game" : @"gta5", @"keys" : maps} mutableCopy];
	[u setObject:_all forKey:@"profiles"];
	[u setObject:p forKey:@"profile"];
	return p;
}
static int at(Map *m, NSString *a, int i) {
	NSArray *v = m[a];
	return i < (int)v.count ? [v[i] intValue] : -1;
}
- (Map *)clean:(id)s {
	if (![s isKindOfClass:NSDictionary.class]) return nil;
	Map *m = [Map new];
	for (NSString *a in Keys.actions) {
		NSArray *v = s[a];
		if (![v isKindOfClass:NSArray.class] || [a isEqual:TALKING]) continue;
		NSMutableArray *ok = [NSMutableArray new];
		for (id x in v)
			if ([x isKindOfClass:NSNumber.class] && [x intValue] >= -1 && [x intValue] < CODES && ok.count < 2) [ok addObject:x];
		m[a] = ok;
	}
	return m;
}
- (NSArray *)cleanStay:(id)s { // for each layout the actions that one press holds, always in the same order
	NSMutableArray *out = [NSMutableArray new];
	for (int l = 0; l < 2; l++) {
		id v = [s isKindOfClass:NSArray.class] && l < (int)[s count] ? s[l] : nil;
		NSMutableArray *ok = [NSMutableArray new];
		for (NSString *a in Keys.actions)
			if (A[place(a)].kind != LAYOUT && ![a isEqual:TALKING] && [v isKindOfClass:NSArray.class] && [v containsObject:a])
				[ok addObject:a];
		[out addObject:ok];
	}
	return out;
}
- (NSArray *)staying {
	NSMutableArray *out = [@[ [NSMutableArray new], [NSMutableArray new] ] mutableCopy];
	for (int l = 0; l < 2; l++)
		for (int i = 0; i < N; i++)
			if (_stay[l][i] && A[i].kind != TALK) [out[l] addObject:@(A[i].id)];
	return out;
}
- (NSArray *)maps { // the keys of this profile, to be saved
	NSMutableArray *out = [NSMutableArray new];
	for (Map *m in _map) {
		Map *d = [m mutableCopy];
		[d removeObjectForKey:TALKING];
		[out addObject:d];
	}
	return out;
}
// The keys for talking are the same in every game, unless a layout needs them for something else. They are kept apart from the profiles and
// never get into a file: a file from somebody else must not open the microphone.
- (void)addTalk {
	for (int l = 0; l < (int)_map.count; l++) {
		[_map[l] removeObjectForKey:TALKING];
		int v[2];
		for (int i = 0; i < 2; i++) v[i] = _talk[i] >= 0 && ![self user:_talk[i] layout:l] ? _talk[i] : -1;
		_map[l][TALKING] = @[ @(v[0]), @(v[1]) ];
	}
	_stay[0][place(TALKING)] = _stay[1][place(TALKING)] = [NSUserDefaults.standardUserDefaults boolForKey:@"talkstays"];
}
- (void)keepKeys {
	[NSUserDefaults.standardUserDefaults setObject:@[ @(_talk[0]), @(_talk[1]) ] forKey:@"talk"];
	[self addTalk];
	[self keep:self.maps as:@"keys"];
}
- (const Game *)game {
	return game(_profile) ?: game(_all[_profile][@"game"]);
}
- (void)load:(NSString *)p {
	_profile = p;
	_layout = 0;
	const Game *g = [self game];
	NSArray *saved = [_all[p][@"keys"] isKindOfClass:NSArray.class] ? _all[p][@"keys"] : nil;
	_map = [NSMutableArray new];
	for (int l = 0; l < 2 && g->layout[l].keys; l++)
		[_map addObject:(l < (int)saved.count ? [self clean:saved[l]] : nil) ?: [Keys defaults:g layout:l]];
	NSUserDefaults *u = NSUserDefaults.standardUserDefaults;
	id (^own)(NSString *, NSString *) = ^(NSString *k, NSString *common) { // version 0.9.0 had one mouse speed for everything
		id v = self->_all[p][k] ?: [u objectForKey:common];
		return [v isKindOfClass:NSNumber.class] ? v : nil;
	};
	_speed = MIN(MAX([own(@"speed", @"mouseSpeed") ?: @SPEED doubleValue], SLOWEST), FASTEST);
	_dead = MIN(MAX([own(@"dead", @"mouseDead") ?: @DEAD doubleValue], 0), 1);
	NSNumber * (^track)(NSString *, double) = ^(NSString *k, double mouse) { // up to version 0.13.0 the mouse and the trackpad had one
		id v = self->_all[p][k];
		return [v isKindOfClass:NSNumber.class] ? v : @(mouse);
	};
	_trackSpeed = MIN(MAX([track(@"trackspeed", _speed) doubleValue], SLOWEST), FASTEST);
	_trackDead = MIN(MAX([track(@"trackdead", _dead) doubleValue], 0), 1);
	double (^part)(NSString *) = ^(NSString *k) {
		id v = self->_all[p][k];
		return MIN(MAX([v isKindOfClass:NSNumber.class] ? [v doubleValue] : 1, SLOWEST), MOST);
	};
	_aimSpeed = part(@"aimspeed");
	_upSpeed = part(@"upspeed");
	NSArray<NSArray *> *stay = [self cleanStay:_all[p][@"stay"]];
	for (int l = 0; l < 2; l++)
		for (int i = 0; i < N; i++) _stay[l][i] = [stay[l] containsObject:@(A[i].id)];
	[self addTalk];
	memset(_on, 0, sizeof _on);
	_invert = [own(@"invert", @"mouseInvert") boolValue];
	_quick = [_all[p][@"quick"] isKindOfClass:NSNumber.class] && [_all[p][@"quick"] boolValue];
}
- (void)keep:(id)v as:(NSString *)k {
	if (!_all[_profile]) _all[_profile] = [NSMutableDictionary new];
	_all[_profile][k] = v;
	[self save];
}
- (void)save {
	NSUserDefaults *u = NSUserDefaults.standardUserDefaults;
	[u setObject:_all forKey:@"profiles"];
	[u setObject:_profile forKey:@"profile"];
}
- (void)setSpeed:(double)v {
	_speed = MIN(MAX(v, SLOWEST), FASTEST);
	[self keepMoves];
}
- (void)setDead:(double)v {
	_dead = MIN(MAX(v, 0), 1);
	[self keepMoves];
}
- (void)setTrackSpeed:(double)v {
	_trackSpeed = MIN(MAX(v, SLOWEST), FASTEST);
	[self keepMoves];
}
- (void)setTrackDead:(double)v {
	_trackDead = MIN(MAX(v, 0), 1);
	[self keepMoves];
}
- (void)keepMoves { // always all four: a trackpad without its own takes after the mouse, see load:
	if (!_all[_profile]) _all[_profile] = [NSMutableDictionary new];
	[_all[_profile]
	    addEntriesFromDictionary:@{@"speed" : @(_speed), @"dead" : @(_dead), @"trackspeed" : @(_trackSpeed), @"trackdead" : @(_trackDead)}];
	[self save];
}
- (void)setAimSpeed:(double)v {
	_aimSpeed = MIN(MAX(v, SLOWEST), MOST);
	[self keep:@(_aimSpeed) as:@"aimspeed"];
}
- (void)setUpSpeed:(double)v {
	_upSpeed = MIN(MAX(v, SLOWEST), MOST);
	[self keep:@(_upSpeed) as:@"upspeed"];
}
- (void)setInvert:(BOOL)v {
	_invert = v;
	[self keep:@(v) as:@"invert"];
}
- (void)setQuick:(BOOL)v {
	_quick = v;
	[self keep:@(v) as:@"quick"];
}

#pragma mark Profiles

- (NSArray *)profiles {
	NSMutableArray *top = [NSMutableArray new], *own = [NSMutableArray new], *rest = [NSMutableArray new];
	for (int i = 0; i < GAME_COUNT; i++) [i < GAME_TOP ? top : rest addObject:@(GAMES[i].id)];
	for (NSString *p in _all)
		if ([self isOwn:p]) [own addObject:p];
	[own sortUsingComparator:^(NSString *x, NSString *y) { return [[self nameOf:x] localizedStandardCompare:[self nameOf:y]]; }];
	return [[top arrayByAddingObjectsFromArray:own] arrayByAddingObjectsFromArray:rest];
}
- (NSString *)nameOf:(NSString *)p {
	return game(p) ? @(game(p)->name) : _all[p][@"name"];
}
- (BOOL)isOwn:(NSString *)p {
	return !game(p);
}
- (NSArray *)layouts {
	NSMutableArray *a = [NSMutableArray new];
	for (int l = 0; l < (int)_map.count; l++) [a addObject:@([self game]->layout[l].name)];
	return a;
}
- (void)setLayout:(int)l {
	if (l < 0 || l >= (int)_map.count) return;
	BOOL other = l != _layout;
	_layout = l;
	if (other) [self letGo];
	[self update];
}
- (BOOL)tellsCar {
	return [self game]->car && _map.count > 1;
}
- (NSString *)title {
	NSString *n = [self nameOf:_profile];
	return _map.count > 1 ? [NSString stringWithFormat:@"%@ · %@", n, self.layouts[_layout]] : n;
}
- (void)choose:(NSString *)p {
	if (!game(p) && !_all[p]) return;
	if (![p isEqual:_profile]) [self load:p];
	[self save];
	[self update];
	if (self.onProfiles) self.onProfiles();
}
- (void)add:(NSString *)name {
	NSString *p = NSUUID.UUID.UUIDString;
	_all[p] = [@{
		@"name" : name,
		@"game" : @([self game]->id),
		@"keys" : self.maps,
		@"speed" : @(_speed),
		@"dead" : @(_dead),
		@"invert" : @(_invert),
		@"quick" : @(_quick),
		@"trackspeed" : @(_trackSpeed),
		@"trackdead" : @(_trackDead),
		@"aimspeed" : @(_aimSpeed),
		@"upspeed" : @(_upSpeed),
		@"stay" : [self staying]
	} mutableCopy];
	[self choose:p];
}
- (void)rename:(NSString *)name {
	if (![self isOwn:_profile]) return;
	_all[_profile][@"name"] = name;
	[self choose:_profile];
}
- (void)remove {
	if (![self isOwn:_profile]) return;
	NSString *back = @([self game]->id);
	[_all removeObjectForKey:_profile];
	[self choose:back];
}

#pragma mark Files

#define FORMAT 1 // raise it only if older versions would misread the file
- (NSData *)file {
	NSMutableArray *maps = [NSMutableArray new];
	for (Map *m in self.maps) {
		NSMutableDictionary *d = [NSMutableDictionary new];
		for (NSString *a in m)
			if (at(m, a, 0) >= 0 || at(m, a, 1) >= 0) d[a] = m[a];
		[maps addObject:d];
	}
	NSDictionary *d = @{
		@"consoleshift-keys" : @(FORMAT),
		@"name" : [self nameOf:_profile],
		@"game" : @([self game]->id),
		@"layouts" : maps,
		@"speed" : @(_speed),
		@"dead" : @(_dead),
		@"invert" : @(_invert),
		@"quick" : @(_quick),
		@"trackspeed" : @(_trackSpeed),
		@"trackdead" : @(_trackDead),
		@"aimspeed" : @(_aimSpeed),
		@"upspeed" : @(_upSpeed),
		@"stay" : [self staying]
	};
	return [NSJSONSerialization dataWithJSONObject:d options:NSJSONWritingPrettyPrinted | NSJSONWritingSortedKeys error:nil];
}
- (NSDictionary *)read:(NSData *)data problem:(NSString **)why { // the file comes from someone else: take only what is known and in range
	NSDictionary *d = data.length && data.length < 100000 ? [NSJSONSerialization JSONObjectWithData:data options:0 error:nil] : nil;
	NSNumber *made = [d isKindOfClass:NSDictionary.class] ? d[@"consoleshift-keys"] ?: d[@"l3r3-keys"]
	                                                      : nil; // the second is the app's old name
	BOOL ours = [made isKindOfClass:NSNumber.class];
	NSArray *maps = ours && [d[@"layouts"] isKindOfClass:NSArray.class] ? d[@"layouts"] : nil;
	const Game *g = ours && [d[@"game"] isKindOfClass:NSString.class] ? game(d[@"game"]) : NULL;
	*why = !ours                          ? @"This is not a file with ConsoleShift keys, or it is damaged."
	       : made.intValue > FORMAT || !g ? @"It was made by a newer version of ConsoleShift. Update ConsoleShift and try again."
	                                      : @"There are no keys in it.";
	if (!ours || !g || made.intValue > FORMAT) return nil;
	NSMutableArray *keys = [NSMutableArray new];
	int found = 0;
	for (int l = 0; l < 2 && g->layout[l].keys; l++) {
		Map *m = l < (int)maps.count ? [self clean:maps[l]] : nil, *ok = [Map new];
		NSMutableSet *seen = [NSMutableSet new]; // one key, one action
		for (NSString *a in Keys.actions) {
			int v[2];
			for (int i = 0; i < 2; i++) {
				v[i] = at(m, a, i);
				if ((v[i] > 255 && v[i] < MOUSE_CODE) || [seen containsObject:@(v[i])]) v[i] = -1;
				if (v[i] < 0) continue;
				[seen addObject:@(v[i])];
				found++;
			}
			ok[a] = @[ @(v[0]), @(v[1]) ];
		}
		[keys addObject:m ? ok : [Keys defaults:g layout:l]];
	}
	if (!found) return nil;
	*why = nil;
	NSString *name = [d[@"name"] isKindOfClass:NSString.class] ? d[@"name"] : @"";
	NSMutableCharacterSet *bad = [NSMutableCharacterSet.controlCharacterSet mutableCopy]; // includes the marks that turn text around
	[bad formUnionWithCharacterSet:NSCharacterSet.newlineCharacterSet];
	name = [[name componentsSeparatedByCharactersInSet:bad] componentsJoinedByString:@""];
	if (name.length > 60) name = [name substringToIndex:[name rangeOfComposedCharacterSequenceAtIndex:60].location];
	name = [name stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceCharacterSet];
	NSMutableDictionary *p = [@{@"name" : name.length ? name : @(g->name), @"game" : @(g->id), @"keys" : keys} mutableCopy];
	for (NSString *k in FEEL)
		if ([d[k] isKindOfClass:NSNumber.class]) p[k] = d[k];
	p[@"stay"] = [self cleanStay:d[@"stay"]];
	return p;
}
- (BOOL)is:(NSDictionary *)a like:(NSDictionary *)b { // the name of the added one may have got a number
	if (![a[@"name"] hasPrefix:b[@"name"]] || ![a[@"game"] isEqual:b[@"game"]]) return NO;
	for (NSString *k in FEEL)
		if (a[k] != b[k] && ![a[k] isEqual:b[k]]) return NO;
	if (![[self cleanStay:a[@"stay"]] isEqual:[self cleanStay:b[@"stay"]]]) return NO;
	NSArray *x = [a[@"keys"] isKindOfClass:NSArray.class] ? a[@"keys"] : nil, *y = b[@"keys"];
	if (x.count != y.count) return NO;
	for (int l = 0; l < (int)y.count; l++) {
		Map *m = [self clean:x[l]];
		for (NSString *k in Keys.actions)
			for (int i = 0; i < 2; i++)
				if (at(m, k, i) != at(y[l], k, i)) return NO;
	}
	return YES;
}
- (void)take:(NSDictionary *)read {
	NSMutableSet *names = [NSMutableSet new];
	for (NSString *p in self.profiles) {
		if ([self isOwn:p] && [self is:_all[p] like:read]) return [self choose:p]; // the same file was opened twice
		[names addObject:[self nameOf:p]];
	}
	NSString *p = NSUUID.UUID.UUIDString, *name = read[@"name"];
	for (int n = 2; [names containsObject:name]; n++) name = [NSString stringWithFormat:@"%@ %d", read[@"name"], n];
	_all[p] = [read mutableCopy];
	_all[p][@"name"] = name;
	[self choose:p];
}

#pragma mark Keys

- (int)code:(NSString *)a slot:(int)i layout:(int)l {
	return at(_map[l], a, i);
}
- (NSString *)set:(int)code action:(NSString *)a slot:(int)i layout:(int)l {
	NSString *from = nil;
	if (code >= 0)
		for (NSString *x in _map[l].allKeys)
			for (int k = 0; k < 2; k++)
				if ([self code:x slot:k layout:l] == code && !([x isEqual:a] && k == i)) {
					[self put:-1 action:x slot:k layout:l];
					from = x;
				} // one key, one action
	if ([a isEqual:TALKING]) {
		if (_talk[!i] == code) _talk[!i] = -1;
		_talk[i] = code;
	} else
		[self put:code action:a slot:i layout:l];
	[self keepKeys];
	return from;
}
- (void)put:(int)code action:(NSString *)a slot:(int)i layout:(int)l {
	int v[2] = {[self code:a slot:0 layout:l], [self code:a slot:1 layout:l]};
	v[i] = code;
	_map[l][a] = @[ @(v[0]), @(v[1]) ];
}
- (NSDictionary *)keysOf:(int)l {
	Map *m = [_map[l] mutableCopy];
	m[TALKING] = @[ @(_talk[0]), @(_talk[1]) ]; // also if this layout needs them for something else
	return m;
}
- (void)putKeys:(NSDictionary *)d layout:(int)l {
	_map[l] = [d mutableCopy];
	for (int i = 0; i < 2; i++) _talk[i] = at(_map[l], TALKING, i);
	[self keepKeys];
}
- (int)talkKey {
	return _talk[0] >= 0 ? _talk[0] : _talk[1];
}
- (BOOL)stays:(NSString *)a layout:(int)l {
	return _stay[l][place(a)];
}
- (void)stay:(BOOL)on action:(NSString *)a layout:(int)l {
	int i = place(a);
	if (A[i].kind == LAYOUT) return;
	_on[i] = NO;
	if (A[i].kind == TALK) {
		[NSUserDefaults.standardUserDefaults setBool:on forKey:@"talkstays"];
		return [self addTalk];
	}
	_stay[l][i] = on;
	[self keep:[self staying] as:@"stay"];
}
- (void)reset:(int)l {
	_map[l] = [Keys defaults:[self game] layout:l];
	memset(_stay[l], 0, sizeof _stay[l]);
	[self keepKeys];
	[self keep:[self staying] as:@"stay"];
}
- (void)resetAll {
	NSString *g = @([self game]->id);
	[_all removeAllObjects];
	_talk[0] = _talk[1] = -1;
	// the first three are from version 0.9.0, see load:, the last two are in the Keyboard menu
	for (NSString *k in @[ @"mouseSpeed", @"mouseDead", @"mouseInvert", @"talk", @"talkstays", @"carkeys", @"typing" ])
		[NSUserDefaults.standardUserDefaults removeObjectForKey:k];
	[self load:g];
	[self choose:g];
}

#pragma mark Presses

- (void)setCaptured:(BOOL)c {
	_captured = c;
	for (int i = 0; i < CODES; i++) {
		_held[i] = _down[i] = NO;
		_more[i] = _next[i] = 0;
		_gen[i]++;
	}
	memset(_on, 0, sizeof _on);
	_slide = (Slide){0};
	_moves[0] = _moves[1] = (Moves){0};
	_rx = _ry = 0;
	if (!c && _tick) {
		dispatch_source_cancel(_tick);
		_tick = nil;
	}
	[self update];
}
- (void)letGo { // another layout is on: what one press held ends. Only talking goes on, if one more press can end it there as well
	int t = place(TALKING);
	BOOL go = _on[t] && _stay[_layout][t] && (at(_map[_layout], TALKING, 0) >= 0 || at(_map[_layout], TALKING, 1) >= 0);
	memset(_on, 0, sizeof _on);
	_on[t] = go;
}
- (BOOL)uses:(int)c {
	return [self user:c layout:_layout] != nil;
}
- (NSString *)user:(int)c layout:(int)l { // the action that has this key
	for (NSString *a in _map[l])
		if (at(_map[l], a, 0) == c || at(_map[l], a, 1) == c) return a;
	return nil;
}
- (BOOL)key:(int)i is:(int)c { // the action number i has this key in the layout that is on
	NSString *a = @(A[i].id);
	return [self code:a slot:0 layout:_layout] == c || [self code:a slot:1 layout:_layout] == c;
}
// With Fn down a MacBook sends Home for the left arrow and so on. A game that has Fn itself still wants the arrow.
static int plain(int c) {
	static const int T[][2] = {{115, 123}, {119, 124}, {121, 125}, {116, 126}, {76, 36}, {117, 51}};
	for (int i = 0; i < 6; i++)
		if (T[i][0] == c) return T[i][1];
	return c;
}
- (BOOL)handle:(NSEvent *)e {
	// Shortcuts with Command stay with the app. Command alone changes nothing: a thumb touches it by accident
	BOOL cmd = (e.modifierFlags & NSEventModifierFlagCommand) != 0;
	[self notice:e];
	switch (e.type) {
		case NSEventTypeKeyDown:
			if (!e.isARepeat) _meant = cmd ? e.keyCode : -1;
			if (cmd) return e.keyCode != _meant; // R held in the game repeats as ⌘R now, and nobody asked for a recording
			if (!e.isARepeat) [self press:_held[FN] && [self uses:FN] ? plain(e.keyCode) : e.keyCode down:YES];
			return YES;
		case NSEventTypeKeyUp:
			[self press:e.keyCode down:NO];
			if ([self uses:FN]) [self press:plain(e.keyCode) down:NO]; // whichever was let go first
			return !cmd;
		case NSEventTypeFlagsChanged: {
			BOOL d = NO;
			int c = [Keys modifier:e down:&d];
			if (cmd && d)
				self.captured = YES; // the two together may open something of macOS, and it would keep the releases of the keys to itself
			else if (c >= 0)
				[self press:c down:d];
			return !cmd;
		}
		case NSEventTypeLeftMouseDown:
		case NSEventTypeRightMouseDown:
		case NSEventTypeOtherMouseDown: [self press:[Keys mouse:e] down:YES]; return YES;
		case NSEventTypeLeftMouseUp:
		case NSEventTypeRightMouseUp:
		case NSEventTypeOtherMouseUp: [self press:[Keys mouse:e] down:NO]; return YES;
		case NSEventTypeMouseMoved:
		case NSEventTypeLeftMouseDragged:
		case NSEventTypeRightMouseDragged:
		case NSEventTypeOtherMouseDragged: [self moveX:e.deltaX y:e.deltaY finger:_finger]; return YES;
		case NSEventTypeScrollWheel: {
			int c = cmd ? -1 : [self wheel:e];
			if (c >= 0) [self roll:c];
			return YES;
		}
		default: return NO;
	}
}
// Up is away from the player, whatever scrolling is set to in macOS. One notch of a wheel is one step, however large macOS makes it.
- (int)wheel:(NSEvent *)e {
	double k = e.isDirectionInvertedFromDevice ? -1 : 1, x = e.scrollingDeltaX * k, y = e.scrollingDeltaY * k;
	BOOL wheel = !e.hasPreciseScrollingDeltas;
	if (wheel && !y && (e.modifierFlags & NSEventModifierFlagShift)) { // macOS has turned it sideways, but Shift is only for running here
		y = x;
		x = 0;
	}
	if (!wheel && e.momentumPhase != NSEventPhaseNone) return -1; // the fingers are in the air
	int d = wheel ? stepTo(x, y) : slide(&_slide, CACurrentMediaTime(), e.phase & (NSEventPhaseBegan | NSEventPhaseMayBegin), x, y);
	return d < 0 ? -1 : WHEEL_CODE + d;
}
- (void)roll:(int)c { // scrolling has nothing to hold, so each step is a short press
	int back = WHEEL_CODE + ((c - WHEEL_CODE) ^ 1);
	_more[back] = 0;
	if (_down[back]) _next[c] = MAX(_next[c], _next[back] + GAP); // never both ways at once
	[self press:c down:YES];
	[self press:c down:NO];
}
- (void)press:(int)c down:(BOOL)d {
	if (c < 0 || c >= CODES || !_captured || d == _held[c]) return;
	_held[c] = d;
	if (d) {
		_more[c] = MIN(_more[c] + 1, c < WHEEL_CODE ? WAIT : NOTCHES);
		if ([self key:place(@"layout") is:c]) {
			_layout = !_layout && _map.count > 1;
			[self letGo];
			if (self.onLayout) self.onLayout();
		}
	}
	[self step:c];
}
// Quick presses must not melt into one: each lasts at least HOLD, with at least GAP before the next. The rest goes through at once.
- (void)step:(int)c {
	BOOL d = _down[c] ? _held[c] && !_more[c] : _more[c] > 0;
	if (d == _down[c]) return;
	double now = CACurrentMediaTime(), left = _next[c] - now;
	if (left <= 0) {
		_down[c] = d;
		_more[c] -= d;
		_next[c] = now + (d ? HOLD : GAP);
		for (int i = 0; d && i < N; i++)
			if (_stay[_layout][i] && [self key:i is:c]) _on[i] = !_on[i];
		[self update];
		[self step:c];
		return;
	}
	int g = ++_gen[c];
	dispatch_after(dispatch_time(DISPATCH_TIME_NOW, left * NSEC_PER_SEC), dispatch_get_main_queue(), ^{
		if (self->_gen[c] == g) [self step:c];
	});
}
// macOS marks what comes from a surface for fingers. A Magic Mouse has one too and may count as a trackpad.
- (void)notice:(NSEvent *)e {
	if (NSEventMaskFromType(e.type) & (NSEventMaskMouseMoved | NSEventMaskLeftMouseDragged | NSEventMaskRightMouseDragged |
	                                   NSEventMaskOtherMouseDragged | NSEventMaskLeftMouseDown | NSEventMaskRightMouseDown))
		_finger = e.subtype == NSEventSubtypeTouch;
}
- (int)reports:(BOOL)f {
	return _reports[f];
}
- (void)moveX:(double)dx y:(double)dy finger:(BOOL)f {
	if (!_captured) return;
	addMove(&_moves[f], CACurrentMediaTime(), dx, dy);
	if (_tick) return;
	_tick = dispatch_source_create(DISPATCH_SOURCE_TYPE_TIMER, 0, DISPATCH_TIMER_STRICT, dispatch_get_main_queue());
	dispatch_source_set_timer(_tick, DISPATCH_TIME_NOW, (_often ? 4 : 8) * NSEC_PER_MSEC, 0);
	__weak Keys *me = self;
	dispatch_source_set_event_handler(_tick, ^{ [me look]; });
	dispatch_resume(_tick);
}
// A mouse reports distance, a stick means speed. The faster the movement, the further the stick; when it stops, the stick is centred.
- (void)look {
	double now = CACurrentMediaTime(), sx = 0, sy = 0;
	for (int f = 0; f < 2; f++) { // each by its own settings, and a finger left on the trackpad does not disturb the mouse
		double x, y, dead = f ? _trackDead : _dead;
		speedOf(&_moves[f], now, WINDOW, _quick && !f, &x, &y); // a trackpad sends 125 reports a second, too few for the quicker way
		_reports[f] = MAX(_reports[f], (int)(_moves[f].n / WINDOW));
		y *= _upSpeed;
		double len = hypot(x, y), v = len * (f ? _trackSpeed : _speed) * (_aims ? _aimSpeed : 1) / FULL;
		if (v <= 0.002) continue;
		double m = dead + (1 - dead) * MIN(v, 1);
		sx += x / len * m;
		sy += y / len * m;
	}
	double over = MAX(hypot(sx, sy), 1);
	_rx = sx / over;
	_ry = sy / over * (_invert ? -1 : 1);
	if (!_moves[0].n && !_moves[1].n && _tick) {
		dispatch_source_cancel(_tick);
		_tick = nil;
	}
	[self update];
}
- (void)update {
	ChiakiControllerState s;
	chiaki_controller_state_set_idle(&s);
	BOOL st[2][4] = {0}, walk = NO, talk = NO;
	if (_captured)
		for (int i = 0; i < N; i++) {
			int a = [self code:@(A[i].id) slot:0 layout:_layout], b = [self code:@(A[i].id) slot:1 layout:_layout];
			if (!(_stay[_layout][i] ? _on[i] : (a >= 0 && _down[a]) || (b >= 0 && _down[b]))) continue;
			switch (A[i].kind) {
				case BTN: s.buttons |= A[i].bit; break;
				case L2: s.l2_state = 255; break;
				case R2: s.r2_state = 255; break;
				case LEFT: st[0][A[i].bit] = YES; break;
				case RIGHT: st[1][A[i].bit] = YES; break;
				case WALK: walk = YES; break;
				case TALK: talk = YES; break;
			}
		}
	_aims = s.l2_state && !_layout; // the second layout is for driving, L2 is the brake there
	float x[2], y[2];
	for (int i = 0; i < 2; i++) {
		x[i] = st[i][3] - st[i][2];
		y[i] = st[i][1] - st[i][0];
		if (x[i] && y[i]) {
			x[i] *= M_SQRT1_2;
			y[i] *= M_SQRT1_2;
		}
	} // on PS5 sticks the vertical axis grows downwards
	if (walk) {
		x[0] *= 0.5;
		y[0] *= 0.5;
	}
	if (!x[1] && !y[1]) {
		x[1] = _rx;
		y[1] = _ry;
	}
	s.left_x = lroundf(x[0] * 32767);
	s.left_y = lroundf(y[0] * 32767);
	s.right_x = lroundf(x[1] * 32767);
	s.right_y = lroundf(y[1] * 32767);
	if (self.send) self.send(s);
	if (talk == _talks) return;
	_talks = talk;
	if (self.onTalk) self.onTalk(talk);
}
@end
