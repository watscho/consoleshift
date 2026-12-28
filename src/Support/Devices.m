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
AudioObjectID gUsual[2], gInPad;
float gQuieter;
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

double wayOfDevice(AudioObjectID d) {
	AudioObjectPropertyAddress a = {kAudioDevicePropertyStreams, kAudioObjectPropertyScopeOutput, kAudioObjectPropertyElementMain};
	AudioObjectID stream[16] = {0};
	UInt32 n = sizeof stream;
	Float64 rate = 0;
	if (AudioObjectGetPropertyData(d, &a, 0, NULL, &n, stream)) stream[0] = 0;
	a = (AudioObjectPropertyAddress){kAudioDevicePropertyNominalSampleRate, kAudioObjectPropertyScopeGlobal,
	                                 kAudioObjectPropertyElementMain};
	n = sizeof rate;
	if (AudioObjectGetPropertyData(d, &a, 0, NULL, &n, &rate) || rate < 8000) return 0;
	UInt32 all = number(d, kAudioDevicePropertyLatency, kAudioObjectPropertyScopeOutput);
	if (stream[0]) all += number(stream[0], kAudioStreamPropertyLatency, kAudioObjectPropertyScopeGlobal);
	return all / rate;
}

// The name comes from the controller: "DualSense Wireless Controller", older ones only the last two words. The model ends with the numbers
// of the maker and the product.
BOOL inPad(AudioObjectID d) {
#ifdef CONSOLESHIFT_TESTS
	if (gInPad != kAudioObjectSystemObject) return d && d == gInPad;
#endif
	if (number(d, kAudioDevicePropertyTransportType, kAudioObjectPropertyScopeGlobal) != kAudioDeviceTransportTypeUSB) return NO;
	NSString *model = text(d, kAudioDevicePropertyModelUID).uppercaseString;
	return [nameOfDevice(d) containsString:@"Wireless Controller"] || [model hasSuffix:@":054C:0CE6"] || [model hasSuffix:@":054C:0DF2"];
}

AudioObjectID padSound(void) {
	AudioObjectID found = 0;
	for (Device *d in soundDevices(NO)) {
		if (!inPad(d.number)) continue;
		if (found) return 0;
		found = d.number;
	}
	return found;
}

// One volume for the whole device, one for the channel: a device has one of them, both or none
float quieter(AudioObjectID d, int channel) {
#ifdef CONSOLESHIFT_TESTS
	if (gInPad != kAudioObjectSystemObject) return gQuieter;
#endif
	float all = 0;
	for (int i = 0; i < 2; i++) {
		AudioObjectPropertyAddress a = {kAudioDevicePropertyVolumeDecibels, kAudioObjectPropertyScopeOutput, i * channel};
		Float32 v = 0;
		UInt32 mute = 0, n = sizeof v;
		if (!AudioObjectGetPropertyData(d, &a, 0, NULL, &n, &v)) all += MIN(v, 0);
		a.mSelector = kAudioDevicePropertyMute;
		n = sizeof mute;
		if (!AudioObjectGetPropertyData(d, &a, 0, NULL, &n, &mute) && mute) all -= 200;
	}
	return all;
}
void turnUp(AudioObjectID d, int channel) {
#ifdef CONSOLESHIFT_TESTS
	if (gInPad != kAudioObjectSystemObject) return (void)(gQuieter = 0);
#endif
	for (int i = 0; i < 2; i++) {
		AudioObjectPropertyAddress a = {kAudioDevicePropertyVolumeScalar, kAudioObjectPropertyScopeOutput, i * channel};
		Float32 v = 1;
		UInt32 mute = 0;
		AudioObjectSetPropertyData(d, &a, 0, NULL, sizeof v, &v);
		a.mSelector = kAudioDevicePropertyMute;
		AudioObjectSetPropertyData(d, &a, 0, NULL, sizeof mute, &mute);
	}
}

NSString *kindOfDevice(AudioObjectID d) {
	if (inPad(d)) return @"in a controller";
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
