#import "Quality.h"

// Mbit/s is the ceiling we ask for; the PS5 decides how much to send (asked for 100, it mostly sent 10-12).
// No 4K or 1440p: the PS5 answers "AvCap failed to initialize video" (checked on 2026-12-25).
// Row numbers are saved in the settings: add new rows at the end, qValues sets the order in the menu.
const PictureMode kPic[PICS] = {
    {"1080p HDR", 1920, 1080, CHIAKI_CODEC_H265_HDR, 100},
    {"1080p", 1920, 1080, CHIAKI_CODEC_H265, 100},
    {"720p", 1280, 720, CHIAKI_CODEC_H265, 30},
    {"540p", 960, 540, CHIAKI_CODEC_H265, 20},
    {"360p", 640, 360, CHIAKI_CODEC_H265, 10},
};
int qGet(NSString *k) {
	int v = (int)[NSUserDefaults.standardUserDefaults integerForKey:k];
	if ([k isEqual:@"picture"]) return v >= 0 && v < PICS ? v : PIC_1080;
	return v == 30 ? 30 : 60;
}
NSString *qName(NSString *k, int v) {
	if ([k isEqual:@"picture"]) return @(kPic[v].name);
	return [NSString stringWithFormat:@"%d fps", v];
}
// Never above 60: asked for 80, 100 or 120, the PS5 sends 30 (checked on 2026-12-25)
NSArray<NSNumber *> *qValues(NSString *k) { return [k isEqual:@"picture"] ? @[ @0, @1, @2, @3, @4 ] : @[ @60, @30 ]; }
