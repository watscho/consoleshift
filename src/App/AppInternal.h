// Private side of the App class: shared state and the methods of every part.
// App is one object split into categories, one file each: App+Session.m, App+Home.m and so on.
#import "Accounts.h"
#import "App.h"
#import "Discovery.h"
#import "Lighter.h"
#import "Log.h"
#import "Quality.h"
#import "Recorder.h"
#import <QuartzCore/QuartzCore.h>
#include <chiaki/opusdecoder.h>
#include <chiaki/regist.h>
#include <chiaki/session.h>
#include <chiaki/thread.h>
#include <stdatomic.h>

// ---- The current PS5 session, defined in App+Session.m. There is only ever one.
extern ChiakiLog gCLog;
extern ChiakiSession gSession;       // valid only while gLive
extern dispatch_semaphore_t gQuit;   // signalled when the session ends
extern ChiakiQuitReason gReason;     // why it ended
extern atomic_bool gLive;            // gSession exists
extern atomic_bool gConnected;       // the PS5 accepted the session
extern atomic_bool gRunning;         // the watching loop is running, including reconnects
extern atomic_bool gWant;            // the user wants to watch
extern atomic_bool gReopen;          // reconnect to apply a new quality
extern atomic_int gAsked;            // the picture this session was asked for, see picked(), 0: none yet
extern atomic_bool gNoVideo;         // the PS5 could not start this quality
extern atomic_bool gRest, gRestSent; // rest mode was asked for / the command was sent
extern atomic_bool gStopping;        // the app is quitting

extern NSString *const kWakeHint; // what to turn on in the PS5 settings so that the Mac can wake it

NSString *refusal(uint32_t reason, NSString *account); // explains a refusal code of the PS5
void threadBegins(ChiakiThreadName name, void *user);  // every thread of the library calls it first
int picked(int picture, int fps);                      // both in one number, never 0
extern double gCallWait;                               // seconds after a session before PSN calls the PS5 again

NSURL *nickURL(NSString *nick); // address of the ID lookup, nil if this cannot be a nickname

#define SUMS 11 // 10 seconds of connection numbers

NSArray<NSArray *> *delays(void);  // rows of the delay menu: seconds, name, explanation
NSString *momentName(int seconds); // "30 Seconds", "Minute"
NSString *firstSentence(NSString *s);
NSString *delayName(double d); // "None", "1 second", "0.15 seconds"

@interface App () {
  @package
	// adding an account
	ChiakiRegist _regist;
	BOOL _registActive;
	NSString *_registHost, *_registConsole, *_pairName;
	NSData *_pairAcc;
	int _webTick;
	// watching
	id _activity; // keeps the Mac awake
	int _tries;
	double _lastEnd;   // when our previous session ended
	BOOL _asDualSense; // connect as a DualSense, for its trigger effects and vibration
	BOOL _carGame;     // the same for a game with keys for driving: the log shows what the PS5 sends in a car, see -[Gamepad tell:]
	double _usual;     // default delay
	double _slid;      // where the delay scale was left
	Needs _needs;      // what delay the network needed in this session
	Few _few;          // the same for Ultra Low
	double _needAge;
	// console status, turning on and rest mode
	int _state; // 200 on, 620 rest mode, 0 not found
	int _misses, _expect;
	double _expectEnd, _lastWake, _wokeAt;
	NSAlert *_endAsk; // the question about rest mode at the end
	BOOL _leaveOn;    // its answer: quit and leave the PS5 on
	double _quitRest; // since when the app waits for rest mode to quit, 0: it does not
	double _nextPoll; // while the window is closed
	id _waiting;      // keeps macOS from slowing us down until the PS5 is on or asleep
	NSString *_read;  // the message that was on screen when the window closed
	NSMenuItem *_iconTop;
	BOOL _iconOpen; // the menu of the menu bar icon is open
	BOOL _mayWake, _wakeFailed, _polling;
	// over the internet
	BOOL _far;         // the current session goes there
	BOOL _byPSN;       // and through PSN, where a new connection takes long
	NSString *_seenAt; // where the PS5 answered last, for turning it on
	int _calls;        // through PSN since the last picture
	BOOL _newToken;    // PSN refused the current one
	NSData *_duid;     // the console that is being called
	NSString *_noUse;  // why it makes no sense to go on
	void (^_farCheck)(void);
	// keyboard and mouse
	BOOL _kb;        // playing with the keyboard
	BOOL _locked;    // the game has the mouse now
	NSString *_slip; // what a slip of the thumb was asked, and until when a second press does it
	double _slipEnd;
	// typing on the PS5
	BOOL _typeOpen;   // its keyboard is open
	int _typeWait;    // changes it has not answered yet
	double _typeSent; // when the last one went out
	int _typeBad;     // connections in a row that failed while asking for its keyboard
	// microphone
	BOOL _talk;                            // switched on until it is switched off
	BOOL _press, _ajar;                    // the key for talking is down; the microphone is open for that key, see talkKey:
	BOOL _works;                           // it is open and the PS5 knows
	int _presses;                          // so that an old timer does not end a new press
	int _voiceAll, _voiceSent, _voicePeak; // for the log
	// speakers and microphones
	NSString *_silent; // the output that is connected but does not play
	NSString *_before; // where macOS sent the sound before it chose a controller
	BOOL _plugged[2];  // the chosen output and microphone were connected when we looked last
	// messages, recording and the mini window
	int _recTick;
	double _toastEnd;
	BOOL _lowDisk, _clipping, _miniNext;
	NSString *_shareFile, *_shareCopy; // the last saved file, and its lighter copy if there is one
	Lighter *_lighter;                 // making that copy now
	NSView *_homeNext;
	// connection hint
	NSMutableArray<NSArray *> *_net;
	double _hintOff, _hintEnd, _hintDelay;
	Totals _sums[SUMS]; // the last seconds, one entry each
	int _sumsN;
	NSMutableArray<NSString *> *_lines; // of the connection report
	NSTimer *_lineTimer;
	Totals _lineWas; // at the last line
	int _run;        // sessions in the report
	NSLayoutConstraint *_numbersWide;
	NSString *_format; // size and colours of the picture
	int _tall;
	BOOL _isHDR;
	double _rtt; // there and back in seconds, first measured while connecting and then every second, 0: unknown
	int _hintKind, _hintPic;
	BOOL _hintMuted, _tipSeen;
	// self-tests only
	NSString *_testShot;
	int _testHDR;              // 1: as if the screen can show HDR, -1: as if it cannot
	NSArray<NSURL *> *_toOpen; // files that started the app
	BOOL _noLock;              // do not capture the real cursor
	BOOL _noPicker;            // do not open the share menu
	NSString *_offered;
	BOOL _pollHidden;                     // ask for the status even when the window is covered
	NSMutableArray<NSString *> *_typeLog; // what would go to the PS5's keyboard
	NSInteger _micMay;                    // the answer of macOS about the microphone
}
- (NSTextField *)label:(NSString *)s size:(CGFloat)sz;
@end

// App+Menu.m: the menu bar and the quality choice
@interface App (Menu)
- (void)buildMenu;
- (void)toggleSharp:(id)x;
- (void)useSharp:(BOOL)on;
- (void)pickQuality:(NSMenuItem *)i;
- (void)pickPopup:(NSPopUpButton *)b;
- (void)set:(NSString *)k to:(long)v;
- (void)syncQuality;
@end

// App+Presets.m: Speed, Balanced, Quality, Custom
@interface App (Presets)
- (void)fillPresets:(NSMenu *)m;
- (BOOL)checkPreset:(NSMenuItem *)i;
- (void)pickPreset:(NSMenuItem *)i;
- (void)usePreset:(int)n;
- (BOOL)canHDR;
- (void)syncPreset;
@end

// App+Delay.m: how far the picture is behind the console
@interface App (Delay)
- (void)fillDelays:(NSMenu *)m;
- (DelayScale *)makeScale:(double)width;
- (void)slideDelay:(NSSlider *)s;
- (void)syncDelay;
- (void)pickDelay:(NSMenuItem *)i;
- (BOOL)isDelay:(NSMenuItem *)i;
- (void)useDelay:(NSNumber *)d;
- (void)useAuto;
- (BOOL)autoOn;
- (BOOL)ultraOn;
- (void)useUltra;
- (void)keep:(double)d auto:(BOOL)on ultra:(BOOL)ultra;
- (void)noteNeed:(NetWin)w;
- (void)applyDelay;
@end

// App+Panel.m: sound and buttons over the picture
@interface App (Panel)
- (NSButton *)makeMute;
- (NSSlider *)makeVolume;
- (void)buildSoundIn:(NSView *)c;
- (void)applySound;
- (void)setVolume:(float)v muted:(BOOL)m;
- (void)toggleMute:(id)x;
- (void)slideVolume:(NSSlider *)s;
- (void)stepVolume:(float)d;
- (void)volumeUp:(id)x;
- (void)volumeDown:(id)x;
- (void)showSound;
- (void)hideSound;
- (void)mouseMoved:(NSEvent *)e;
- (void)mouseEntered:(NSEvent *)e;
- (void)mouseExited:(NSEvent *)e;
@end

// App+MiniWindow.m: the small window above all apps
@interface App (MiniWindow)
- (void)toggleMini:(id)x;
- (void)leaveMini;
- (void)leaveMini:(BOOL)focus;
- (void)miniLook;
@end

// App+Controller.m: a DualSense or another controller connected to the Mac
@interface App (Controller)
- (BOOL)playing;
- (void)syncPad;
- (void)padCame:(BOOL)came;
- (void)togglePad:(id)x;
- (void)togglePadFx:(id)x;
- (NSString *)feelText;
- (void)cableCame;
- (BOOL)tellQuiet;
- (void)tapPS:(id)x;
- (void)padInfo:(id)x;
@end

// App+Keyboard.m: playing with the keyboard and mouse: capturing and releasing the cursor
@interface App (Keyboard)
- (void)toggleKeys:(id)x;
- (void)tellLayout;
- (void)car:(BOOL)in;
- (void)toggleCarKeys:(id)x;
- (void)stopKeys;
- (void)grabMouse;
- (void)freeMouse;
- (BOOL)slip:(NSString *)question;
- (NSEvent *)keysEvent:(NSEvent *)e;
- (void)editKeys:(id)x;
- (void)pickProfile:(NSMenuItem *)i;
- (void)syncProfiles;
- (void)mouseFaster:(id)x;
- (void)mouseSlower:(id)x;
- (void)mouseSpeed:(double)k;
@end

// App+Typing.m: typing on the PS5 with the Mac's keyboard
@interface App (Typing)
- (void)buildTypingIn:(NSView *)c;
- (BOOL)canType;
- (void)keyboardEvent:(ChiakiEvent *)e;
- (void)showTyping;
- (void)endTyping:(NSString *)why;
- (void)acceptText:(id)x;
- (void)rejectText:(id)x;
- (void)toggleTyping:(id)x;
@end

// App+Devices.m: which speakers and which microphone
@interface App (Devices)
- (void)startDevices;
- (NSString *)connected:(BOOL)in;
- (void)useDevices;
- (void)devicesChanged;
- (void)noSound;
- (void)pickDevice:(NSMenuItem *)i;
- (void)fillDevices;
@end

// App+Mic.m: the Mac's microphone in the PS5's voice chat
void openVoice(void);  // after gSession was created
void closeVoice(void); // before gSession is gone
@interface App (Mic)
- (void)buildMic;
- (BOOL)talking;
- (void)syncMic;
- (void)toggleMic:(id)x;
- (void)startMic;
- (void)stopMic;
- (void)talkKey:(BOOL)down;
- (void)leaveMic;
- (NSString *)talkSign;
- (void)tellMic;
- (void)micWithout:(double)seconds;
@end

// App+Hints.m: suggests a longer delay or a lighter picture when frames get lost or come late
@interface App (Hints)
- (void)buildHintIn:(NSView *)c;
- (void)net:(NetWin)w;
- (void)noteLost:(BOOL)lost late:(BOOL)late need:(double)need by:(Blame)b;
- (void)show:(NSString *)title text:(NSString *)text yes:(NSString *)yes no:(NSString *)no;
- (void)placeHint;
- (void)showTip;
- (void)endTip;
- (void)takeHint:(id)x;
- (void)dropHint:(id)x;
- (void)forgetNet;
- (void)renew;
- (void)toggleHints:(id)x;
@end

// App+Numbers.m: frames, speed and losses in the corner of the picture
@interface App (Numbers)
- (void)buildNumbersIn:(NSView *)c;
- (void)toggleNumbers:(id)x;
- (void)toggleDetails:(id)x;
- (void)countNumbers;
- (NSAttributedString *)details:(Timing)w fps:(double)fps speed:(NSString *)speed lost:(int)lost late:(int)late;
@end

// App+Report.m: the numbers of every second for a CSV file
@interface App (Report)
- (void)keepLines:(BOOL)on;
- (void)addLine:(Totals)t timing:(Timing)w;
- (void)saveReport:(id)x;
- (void)reportTo:(NSURL *)u;
@end

// App+Capture.m: screenshots, recording and saving the last moment
@interface App (Capture)
- (void)buildBadgeIn:(NSView *)c;
- (BOOL)canCapture;
- (void)toast:(NSString *)t;
- (void)toast:(NSString *)t share:(BOOL)share;
- (void)showRec;
- (void)screenshot:(id)x;
- (void)toggleRecording:(id)x;
- (void)stopRecording;
- (void)saved:(NSString *)path error:(NSError *)e;
- (void)saveClip:(id)x;
- (void)clip:(NSString *)path sec:(double)sec error:(NSError *)e;
- (void)pickMoment:(NSMenuItem *)i;
- (void)syncMoment;
- (void)showCaptures:(id)x;
@end

// App+Share.m: the macOS share menu for the last saved file
@interface App (Share)
- (void)keepForShare:(NSString *)path;
- (NSString *)shareTitle;
- (void)syncShare;
- (void)share:(id)x;
- (void)stopShare;
@end

// App+Home.m: the account list
@interface App (Home)
- (void)buildHomeIn:(NSView *)c;
- (NSButton *)rowButton:(NSString *)t action:(SEL)sel uid:(NSString *)uid;
- (NSView *)row:(NSDictionary *)a;
- (void)showHome:(NSString *)msg;
- (NSMutableDictionary *)find:(NSString *)uid;
- (void)connectRow:(NSButton *)b;
- (void)copyID:(NSButton *)b;
- (void)renameRow:(NSButton *)b;
- (void)deleteRow:(NSButton *)b;
@end

// App+Online.m: Local or Online, signing in to PSN, the address of the home and both ways over the internet
NSString *wayName(Route w);
NSString *homeName(NSString *s); // the address if it can be one, otherwise nil
@interface App (Online)
- (NSPopUpButton *)wayMenu:(NSDictionary *)a;
- (void)pickWay:(NSPopUpButton *)b;
- (void)wayChanged:(NSString *)msg;
- (BOOL)readyFor:(NSDictionary *)a then:(void (^)(void))then;
- (void)askHome:(NSMutableDictionary *)a then:(void (^)(void))then;
- (void)findHome:(NSButton *)b;
- (void)signIn:(NSMutableDictionary *)a then:(void (^)(void))then;
- (void)signOut:(NSMutableDictionary *)a;
- (BOOL)ask:(NSDictionary *)k found:(Found *)f;
- (void)sayNoHome;
- (ChiakiHolepunchSession)call:(NSDictionary *)k found:(Found *)f;
- (void)noPicture;
@end

// App+Pairing.m: adding an account: ID lookup and linking with the code from the PS5
@interface App (Pairing)
- (void)showPair;
- (void)fitPair;
- (void)byNick:(id)x;
- (void)nickSay:(NSString *)t;
- (void)endLookup:(NSString *)t;
- (void)readWeb;
- (void)pair:(id)x;
- (void)paired:(NSDictionary *)key;
- (void)addAccount:(id)x;
- (void)askLoginPin:(BOOL)wrong;
@end

// App+Power.m: console status, turning on and rest mode
@interface App (Power)
- (NSArray<NSDictionary *> *)recent;
- (void)poll;
- (void)state:(int)code app:(NSString *)app ip:(NSString *)ip;
- (void)showState:(NSString *)app;
- (void)stayAwake;
- (void)expect:(int)code;
- (void)turnOn:(id)x;
- (void)rest:(id)x;
- (void)restNow;
- (void)restAndQuit;
- (int)atEnd;
- (void)pickEnd:(NSMenuItem *)i;
- (BOOL)mayRest;
- (void)endPlay:(void (^)(BOOL rest))then;
@end
enum { END_ASK, END_ON, END_REST }; // what to do with the PS5 when the user is done, saved by number
void soon(void (^b)(void));
BOOL macLeaves(NSAppleEventDescriptor *e); // the Mac itself wants the app to quit

// App+MenuBar.m: the icon in the macOS menu bar
@interface App (MenuBar)
- (void)startIcon;
- (void)toggleIcon:(id)x;
- (NSString *)iconState;
- (void)syncIcon;
- (void)openWindow:(id)x;
- (void)tellIcon;
@end

// App+Session.m: connecting, watching and reconnecting
@interface App (Session)
- (void)disconnect:(id)x;
- (void)view:(NSDictionary *)acc;
- (void)finish:(NSString *)msg;
- (BOOL)ours;
- (BOOL)wake:(NSData *)key at:(const char *)ip console:(const char *)mine;
- (void)met:(Found)f with:(NSString *)uid;
- (BOOL)search:(NSDictionary *)k found:(Found *)f;
- (BOOL)rouse:(NSData *)key at:(Found *)f;
- (double)oneSession:(NSDictionary *)k;
@end

#ifdef CONSOLESHIFT_TESTS
// App+SelfTest.m: self-tests without a console, compiled only into the test build (make test)
@interface App (SelfTest)
- (BOOL)selfTestBeforeHome; // YES: a test took over, do not start normally
- (BOOL)selfTestWithHome;
- (void)shot:(NSView *)v to:(NSString *)path;
- (void)delaytest:(NSString *)file plan:(NSArray<NSString *> *)plan;
- (void)timingtest:(NSString *)file;
- (void)autotest:(NSString *)file out:(NSString *)png;
- (void)mousetest;
- (void)presettest:(NSString *)png;
- (void)pacetest:(NSString *)file out:(NSString *)csv details:(BOOL)details;
- (void)reporttest:(NSString *)file out:(NSString *)csv;
- (void)miniReport:(const char *)when png:(NSString *)png;
- (void)keytest:(NSString *)file out:(NSString *)png;
- (void)padtest:(NSString *)file out:(NSString *)png;
- (void)sharetest:(NSString *)file out:(NSString *)png;
- (void)icontest:(NSString *)png;
- (void)sharptest:(NSString *)file out:(NSString *)png;
- (void)ultratest:(NSString *)file hdr:(NSString *)hdr out:(NSString *)png;
- (void)typetest:(NSString *)file out:(NSString *)png;
- (void)mictest:(NSString *)file out:(NSString *)png;
- (void)cabletest;
- (void)airtest;
- (void)sensetest;
- (void)hintSides:(NSString *)png;
- (void)hinttest:(NSString *)file net:(NSString *)net press:(NSString *)press out:(NSString *)png;
- (void)rectest:(NSString *)file out:(NSString *)png;
- (void)selftest:(NSString *)file jitter:(double)ms out:(NSString *)png;
@end
#endif

#ifdef CONSOLESHIFT_TESTS
int selfTestCommand(int argc, const char **argv); // tests without a window; -1 if the arguments are not for them
#endif
