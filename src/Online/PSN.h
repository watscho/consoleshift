// Playing over the internet through PSN: signing in, the list of the user's consoles and the way to one of them. Sony helps the Mac and the
// PS5 to find each other, the picture then goes straight between the two. All of this blocks, so never on the main queue.
#import <Foundation/Foundation.h>
#include <netinet/in.h>
#include <chiaki/remote/holepunch.h>

typedef enum {
	PSN_OK,
	PSN_STOPPED, // the user did not want to wait any longer
	PSN_SIGNIN,  // the sign-in is over, a new one is needed
	PSN_OFFLINE, // Sony did not answer
	PSN_REFUSED, // it did, but with an error
	PSN_NONE,    // it knows no PS5 of this account
	PSN_ASLEEP,  // the PS5 did not come
	PSN_NOWAY    // it did, but no packets get through
} PsnEnd;
typedef enum { PSN_ASKING, PSN_WAKING, PSN_PUNCHING } PsnStep;

// The page where the user signs in, and what is in the address at which it ends: the code, nil for every other address
NSURL *psnPage(void);
NSString *psnCode(NSURL *url);
// Whether an address belongs to Sony
BOOL psnOwn(NSURL *url);

// A sign-in is kept as {token, refresh, until}. It begins with a code and is renewed with its `refresh`.
PsnEnd psnBegin(NSString *code, NSDictionary **sign);
PsnEnd psnRenew(NSDictionary *old, NSDictionary **sign);
// The account that has signed in: 8 bytes, as in the account list
PsnEnd psnWho(NSString *token, NSData **account);
// Every PS5 with Remote Play on: {duid, ps5}, the second is its name
PsnEnd psnConsoles(NSString *token, NSArray<NSDictionary *> **list);

// Calls the PS5 and opens the way to it. `want` is asked ten times a second whether to go on. The result belongs to the session of the
// library that gets it; psnDrop is for one that never got there.
ChiakiHolepunchSession psnReach(NSString *token, NSData *duid, BOOL (^want)(void), void (^step)(PsnStep), PsnEnd *end);
void psnDrop(ChiakiHolepunchSession way);

// The outside address of this home, asked over the card that leads to `inside` and past a VPN. nil if nobody answered.
NSString *homeAddress(NSString *inside);
