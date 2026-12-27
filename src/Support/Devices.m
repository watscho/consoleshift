#import "Devices.h"

@implementation Device
@end

static UInt32 number(AudioObjectID d, AudioObjectPropertySelector what, AudioObjectPropertyScope side) { // 0 if it has none
	AudioObjectPropertyAddress a = {what, side, kAudioObjectPropertyElementMain};
	UInt32 v = 0, n = sizeof v;
	return AudioObjectGetPropertyData(d, &a, 0, NULL, &n, &v) ? 0 : v;
}

static NSString *text(AudioObjectID d, AudioObjectPropertySelector what) {
	AudioObjectPropertyAddress a = {what, kAudioObjectPropertyScopeGlobal, kAudioObjectPropertyElementMain};
	CFStringRef v = NULL;
	UInt32 n = sizeof v;
	return AudioObjectGetPropertyData(d, &a, 0, NULL, &n, &v) ? nil : CFBridgingRelease(v);
}

NSArray<Device *> *soundDevices(BOOL in) {
	AudioObjectPropertyAddress a = {kAudioHardwarePropertyDevices, kAudioObjectPropertyScopeGlobal, kAudioObjectPropertyElementMain};
	NSMutableArray *out = [NSMutableArray new];
	UInt32 n = 0;
	if (AudioObjectGetPropertyDataSize(kAudioObjectSystemObject, &a, 0, NULL, &n) || !n) return out;
	NSMutableData *all = [NSMutableData dataWithLength:n];
	if (AudioObjectGetPropertyData(kAudioObjectSystemObject, &a, 0, NULL, &n, all.mutableBytes)) return out;
	for (UInt32 i = 0; i < n / sizeof(AudioObjectID); i++) {
		Device *d = [Device new];
		d.number = ((const AudioObjectID *)all.bytes)[i];
		d.uid = uidOfDevice(d.number);
		d.name = nameOfDevice(d.number);
		AudioObjectPropertyScope side = in ? kAudioObjectPropertyScopeInput : kAudioObjectPropertyScopeOutput;
		BOOL offered = number(d.number, kAudioDevicePropertyDeviceCanBeDefaultDevice, side); // other apps keep devices for themselves
#ifdef CONSOLESHIFT_TESTS
		offered |= [d.uid hasPrefix:in ? @"local.consoleshift.ear" : @"local.consoleshift.speaker"];
#endif
		if (offered && d.uid && d.name) [out addObject:d];
	}
	return out;
}

#ifdef CONSOLESHIFT_TESTS
AudioObjectID gUsual[2];
#endif
AudioObjectID usualDevice(BOOL in) {
#ifdef CONSOLESHIFT_TESTS
	if (gUsual[in]) return gUsual[in];
#endif
	return number(kAudioObjectSystemObject, in ? kAudioHardwarePropertyDefaultInputDevice : kAudioHardwarePropertyDefaultOutputDevice,
	              kAudioObjectPropertyScopeGlobal);
}

AudioObjectID soundDevice(NSString *uid, BOOL in) {
	for (Device *d in uid ? soundDevices(in) : nil)
		if ([d.uid isEqual:uid]) return d.number;
	return usualDevice(in);
}

NSString *nameOfDevice(AudioObjectID d) { return text(d, kAudioObjectPropertyName); }

NSString *uidOfDevice(AudioObjectID d) { return text(d, kAudioDevicePropertyDeviceUID); }

NSString *kindOfDevice(AudioObjectID d) {
	switch (number(d, kAudioDevicePropertyTransportType, kAudioObjectPropertyScopeGlobal)) {
		case kAudioDeviceTransportTypeBuiltIn: return @"built-in";
		case kAudioDeviceTransportTypeBluetooth:
		case kAudioDeviceTransportTypeBluetoothLE: return @"Bluetooth";
		case kAudioDeviceTransportTypeUSB: return @"USB";
		case kAudioDeviceTransportTypeHDMI:
		case kAudioDeviceTransportTypeDisplayPort: return @"in a display";
		case kAudioDeviceTransportTypeAirPlay: return @"AirPlay";
		case kAudioDeviceTransportTypeContinuityCaptureWired:
		case kAudioDeviceTransportTypeContinuityCaptureWireless: return @"in an iPhone";
		case kAudioDeviceTransportTypeUnknown: return d ? @"unknown" : @"none";
		default: return @"of another kind";
	}
}

void watchDevices(void (^changed)(void)) {
	static const AudioObjectPropertySelector S[] = {kAudioHardwarePropertyDevices, kAudioHardwarePropertyDefaultInputDevice,
	                                                kAudioHardwarePropertyDefaultOutputDevice};
	for (int i = 0; i < 3; i++) {
		AudioObjectPropertyAddress a = {S[i], kAudioObjectPropertyScopeGlobal, kAudioObjectPropertyElementMain};
		AudioObjectAddPropertyListenerBlock(kAudioObjectSystemObject, &a, dispatch_get_main_queue(),
		                                    ^(UInt32 n, const AudioObjectPropertyAddress *x) { changed(); });
	}
}
