// Picture sizes and frame rates the PS5 is asked for. Setting keys: "picture" (row in kPic) and "fps".
#import <Foundation/Foundation.h>
#include <chiaki/common.h>
#include <chiaki/session.h>

typedef struct {
	const char *name;
	unsigned w, h;
	ChiakiCodec codec;
	unsigned mbit;
} PictureMode;
enum { PIC_HDR = 0, PIC_1080 = 1, PICS = 5 };
extern const PictureMode kPic[PICS];

int qGet(NSString *k);                     // current value of a setting, always valid
NSString *qName(NSString *k, int v);       // its name in the menus
NSArray<NSNumber *> *qValues(NSString *k); // choices in menu order
