// Linked PlayStation accounts. The keys live only in ~/Library/Application Support/local.ps5-view/accounts.plist (0600).
#import <Foundation/Foundation.h>

// Record: uid, name, account (8-byte ID, may be missing), regist_key, rp_key, target, host, console (the number of the PS5, once known),
// last (when it was last used). For playing over the internet: way ("psn" or "address", none at home), home (the address of the home
// there), psn (token, refresh, until: the sign-in; duid, ps5: the console and its name).
NSMutableArray<NSMutableDictionary *> *loadAccounts(void);
BOOL saveAccounts(NSArray *list);
// Same ID: update the key instead of adding the account twice
NSMutableDictionary *putAccount(NSMutableArray<NSMutableDictionary *> *list, NSDictionary *key, NSString *name);
// Account ID: 8 bytes in base64 or a plain number
BOOL parseAccount(NSString *s, uint8_t out[8]);
// The ID as a plain number, nil if unknown
NSString *accountNumber(NSDictionary *a);
// How this account reaches the PS5
typedef enum { WAY_LOCAL, WAY_PSN, WAY_ADDRESS } Route;
Route wayOf(NSDictionary *a);
void setWay(NSMutableDictionary *a, Route w);
