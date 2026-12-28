#import "Accounts.h"

static NSString *dataFile(NSString *name) {
	NSString *dir = [NSSearchPathForDirectoriesInDomains(NSApplicationSupportDirectory, NSUserDomainMask, YES).firstObject
	    stringByAppendingPathComponent:@"local.ps5-view"];
	[NSFileManager.defaultManager createDirectoryAtPath:dir
	                        withIntermediateDirectories:YES
	                                         attributes:@{
		                                         NSFilePosixPermissions : @0700
	                                         }
	                                              error:nil];
	return [dir stringByAppendingPathComponent:name];
}
BOOL saveAccounts(NSArray *list) {
	NSData *x = [NSPropertyListSerialization dataWithPropertyList:list format:NSPropertyListXMLFormat_v1_0 options:0 error:nil];
	NSString *f = dataFile(@"accounts.plist"), *tmp = [f stringByAppendingString:@".new"];
	if (!x || ![NSFileManager.defaultManager createFileAtPath:tmp contents:x attributes:@{NSFilePosixPermissions : @0600}]) return NO;
	return rename(tmp.fileSystemRepresentation, f.fileSystemRepresentation) == 0;
}
NSMutableArray<NSMutableDictionary *> *loadAccounts(void) {
	NSMutableArray *out = [NSMutableArray new];
	NSData *x = [NSData dataWithContentsOfFile:dataFile(@"accounts.plist")];
	NSArray *a = x ? [NSPropertyListSerialization propertyListWithData:x options:0 format:NULL error:nil] : nil;
	if ([a isKindOfClass:NSArray.class]) {
		for (NSDictionary *d in a)
			if ([d isKindOfClass:NSDictionary.class]) [out addObject:[d mutableCopy]];
		return out;
	}
	// key from the first version, which had a single account
	NSDictionary *old = x ? nil : [NSDictionary dictionaryWithContentsOfFile:dataFile(@"ps5.plist")];
	if (old) {
		NSMutableDictionary *d = [old mutableCopy];
		d[@"uid"] = NSUUID.UUID.UUIDString;
		d[@"name"] = @"First account";
		[out addObject:d];
		if (saveAccounts(out)) [NSFileManager.defaultManager removeItemAtPath:dataFile(@"ps5.plist") error:nil];
	}
	return out;
}
// Same ID: update the key instead of adding the account twice
NSMutableDictionary *putAccount(NSMutableArray<NSMutableDictionary *> *list, NSDictionary *key, NSString *name) {
	NSMutableDictionary *d = nil;
	for (NSMutableDictionary *x in list)
		if (key[@"account"] && [x[@"account"] isEqual:key[@"account"]]) d = x;
	if (!d) {
		d = [NSMutableDictionary new];
		d[@"uid"] = NSUUID.UUID.UUIDString;
		[list addObject:d];
	}
	[d addEntriesFromDictionary:key];
	if (name.length) d[@"name"] = name;
	if (![d[@"name"] length]) d[@"name"] = [NSString stringWithFormat:@"Account %lu", (unsigned long)list.count];
	return d;
}

// Account ID: 8 bytes in base64 or a plain number
BOOL parseAccount(NSString *s, uint8_t out[8]) {
	s = [s stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
	if (s.length >= 15 && s.length <= 20 &&
	    [s rangeOfCharacterFromSet:NSCharacterSet.decimalDigitCharacterSet.invertedSet].location == NSNotFound) {
		uint64_t v = strtoull(s.UTF8String, NULL, 10);
		for (int i = 0; i < 8; i++) out[i] = (v >> (8 * i)) & 0xff;
		return YES;
	}
	NSData *d = [[NSData alloc] initWithBase64EncodedString:s options:0];
	if (d.length != 8) return NO;
	memcpy(out, d.bytes, 8);
	return YES;
}

// The same ID as a plain number, as in the address on Sony's page
NSString *accountNumber(NSDictionary *a) {
	NSData *d = a[@"account"];
	if (d.length != 8) return nil;
	const uint8_t *b = d.bytes;
	uint64_t v = 0;
	for (int i = 7; i >= 0; i--) v = v << 8 | b[i];
	return [NSString stringWithFormat:@"%llu", v];
}

Route wayOf(NSDictionary *a) { return [a[@"way"] isEqual:@"psn"] ? WAY_PSN : [a[@"way"] isEqual:@"address"] ? WAY_ADDRESS : WAY_LOCAL; }

void setWay(NSMutableDictionary *a, Route w) { a[@"way"] = w == WAY_PSN ? @"psn" : w == WAY_ADDRESS ? @"address" : nil; }
