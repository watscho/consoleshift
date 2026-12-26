#import "Recorder.h"
#import "Log.h"
#import <QuartzCore/QuartzCore.h>

NSString *captureDir(void) {
	NSString *d = [NSSearchPathForDirectoriesInDomains(NSMoviesDirectory, NSUserDomainMask, YES).firstObject
	    stringByAppendingPathComponent:@"ConsoleShift"];
	[NSFileManager.defaultManager createDirectoryAtPath:d withIntermediateDirectories:YES attributes:nil error:nil];
	return d;
}
NSString *captureName(NSString *kind, NSString *ext) {
	NSDateFormatter *f = [NSDateFormatter new];
	f.locale = [NSLocale localeWithLocaleIdentifier:@"en_US_POSIX"];
	f.dateFormat = @"yyyy-MM-dd 'at' HH.mm.ss";
	NSString *b = [captureDir() stringByAppendingPathComponent:[kind stringByAppendingString:[f stringFromDate:NSDate.date]]],
	         *p = [b stringByAppendingPathExtension:ext];
	for (int i = 2; [NSFileManager.defaultManager fileExistsAtPath:p]; i++)
		p = [[NSString stringWithFormat:@"%@ (%d)", b, i] stringByAppendingPathExtension:ext];
	return p;
}
double freeGB(void) {
	return [[NSFileManager.defaultManager attributesOfFileSystemForPath:captureDir() error:nil][NSFileSystemFreeSize] doubleValue] / 1e9;
}

@implementation Recorder {
	AVAssetWriter *_w;
	AVAssetWriterInput *_v, *_a;
	CMAudioFormatDescriptionRef _af;
	int _rate, _ch;
	double _first, _last;
	int64_t _written;
	NSMutableArray *_vq, *_aq; // what the file has not accepted yet
}
- (instancetype)initWithVideo:(CMVideoFormatDescriptionRef)vf
                        audio:(CMAudioFormatDescriptionRef)af
                         rate:(int)rate
                     channels:(int)ch
                           at:(double)pts {
	self = [super init];
	_path = captureName(@"PS5 ", @"mp4");
	NSError *e = nil;
	_vq = [NSMutableArray new];
	_aq = [NSMutableArray new];
	_w = [AVAssetWriter assetWriterWithURL:[NSURL fileURLWithPath:_path] fileType:AVFileTypeMPEG4 error:&e];
	if (!_w) {
		LogLine(@"recording not started: %@", e);
		return nil;
	}
	_v = [AVAssetWriterInput assetWriterInputWithMediaType:AVMediaTypeVideo outputSettings:nil sourceFormatHint:vf];
	_v.expectsMediaDataInRealTime = YES;
	[_w addInput:_v];
	if (af) {
		_af = (CMAudioFormatDescriptionRef)CFRetain(af);
		_rate = rate;
		_ch = ch;
		_a = [AVAssetWriterInput assetWriterInputWithMediaType:AVMediaTypeAudio
		                                        outputSettings:@{
			                                        AVFormatIDKey : @(kAudioFormatMPEG4AAC),
			                                        AVSampleRateKey : @(rate),
			                                        AVNumberOfChannelsKey : @(ch),
			                                        AVEncoderBitRateKey : @(ch > 1 ? 256000 : 128000)
		                                        }];
		_a.expectsMediaDataInRealTime = YES;
		[_w addInput:_a];
	}
	if (![_w startWriting]) {
		LogLine(@"recording not started: %@", _w.error);
		return nil;
	}
	[_w startSessionAtSourceTime:CMTimeMakeWithSeconds(pts, 90000)];
	_first = pts;
	_last = pts - 1e6;
	LogLine(@"recording started: %@", _path.lastPathComponent);
	return self;
}
- (void)dealloc {
	if (_af) CFRelease(_af);
}
- (double)seconds {
	return MAX(_last - _first, 0);
}
- (BOOL)failed {
	return _w.status == AVAssetWriterStatusFailed;
}

- (void)video:(CMBlockBufferRef)bb size:(size_t)sz format:(CMVideoFormatDescriptionRef)f pts:(double)pts step:(double)step key:(BOOL)key {
	_last = pts = MAX(pts, _last + 0.002); // the clock correction may step back, but time in a file must only grow
	CMSampleTimingInfo ti = {CMTimeMakeWithSeconds(step, 90000), CMTimeMakeWithSeconds(pts, 90000), kCMTimeInvalid};
	CMSampleBufferRef sb = NULL;
	if (CMSampleBufferCreateReady(NULL, bb, f, 1, 1, &ti, 1, &sz, &sb)) return;
	if (!key)
		CFDictionarySetValue((CFMutableDictionaryRef)CFArrayGetValueAtIndex(CMSampleBufferGetSampleAttachmentsArray(sb, true), 0),
		                     kCMSampleAttachmentKey_NotSync, kCFBooleanTrue);
	[_vq addObject:CFBridgingRelease(sb)];
	[self pump];
}
// The file does not always take data at once, especially when the beginning comes from memory in one batch. The rest waits in a queue.
- (BOOL)pump {
	NSUInteger n = 0;
	while (n < _vq.count && _v.readyForMoreMediaData && [_v appendSampleBuffer:(__bridge CMSampleBufferRef)_vq[n]]) n++;
	if (n) [_vq removeObjectsInRange:NSMakeRange(0, n)];
	NSUInteger k = 0;
	while (k < _aq.count && _a.readyForMoreMediaData && [_a appendSampleBuffer:(__bridge CMSampleBufferRef)_aq[k]]) k++;
	if (k) [_aq removeObjectsInRange:NSMakeRange(0, k)];
	return !_vq.count && !_aq.count;
}
// The sound track is continuous: gaps are filled with silence and extra samples dropped, or sound would drift from the picture
- (void)audio:(NSData *)d samples:(size_t)n pts:(double)pts {
	if (!_a) return;
	double due = _first + (double)_written / _rate, gap = pts - due;
	if (gap < -0.04 || (!_written && gap < 0)) return;
	if (gap > 0.04 || !_written)
		for (int64_t miss = llround(gap * _rate); miss > 0;) {
			size_t k = MIN(miss, _rate / 10);
			if (![self pcm:[NSMutableData dataWithLength:k * _ch * 2] samples:k]) return;
			miss -= k;
		}
	[self pcm:d samples:n];
}
- (BOOL)pcm:(NSData *)d samples:(size_t)n {
	CMBlockBufferRef bb = NULL;
	if (CMBlockBufferCreateWithMemoryBlock(NULL, NULL, d.length, NULL, NULL, 0, d.length, kCMBlockBufferAssureMemoryNowFlag, &bb))
		return NO;
	CMBlockBufferReplaceDataBytes(d.bytes, bb, 0, d.length);
	CMSampleBufferRef sb = NULL;
	BOOL ok = NO;
	if (!CMAudioSampleBufferCreateReadyWithPacketDescriptions(
	        NULL, bb, _af, n, CMTimeAdd(CMTimeMakeWithSeconds(_first, _rate), CMTimeMake(_written, _rate)), NULL, &sb)) {
		[_aq addObject:CFBridgingRelease(sb)];
		ok = YES;
		[self pump];
	}
	CFRelease(bb);
	if (ok) _written += n;
	return ok;
}
- (void)finish:(void (^)(NSString *path, NSError *e))done {
	NSString *p = _path;
	double sec = self.seconds;
	AVAssetWriter *w = _w;
	if (w.status != AVAssetWriterStatusWriting) {
		done(p, w.error ?: [NSError errorWithDomain:@"ConsoleShift" code:1 userInfo:nil]);
		return;
	}
	dispatch_async(dispatch_get_global_queue(QOS_CLASS_USER_INITIATED, 0), ^{ // write the rest of the queue and close the file
		for (int i = 0; i < 4000 && w.status == AVAssetWriterStatusWriting && ![self pump]; i++) usleep(2000);
		NSUInteger left = self->_vq.count;
		if (w.status != AVAssetWriterStatusWriting) {
			done(p, w.error);
			return;
		}
		[self->_v markAsFinished];
		[self->_a markAsFinished];
		[w finishWritingWithCompletionHandler:^{
			LogLine(@"recording finished: %@, %.1f s, frames left out %lu, %@", p.lastPathComponent, sec, (unsigned long)left,
			        w.error ?: @"no errors");
			done(p, w.status == AVAssetWriterStatusCompleted ? nil : w.error);
		}];
	});
}
@end

@implementation Chunk
@end

// Writes a finished piece from memory to a file: picture without re-encoding, sound as AAC. The first frame must be a keyframe.
void writeClip(NSArray<Chunk *> *v, NSArray<Chunk *> *a, CMVideoFormatDescriptionRef vf, CMAudioFormatDescriptionRef af, int rate, int ch,
               void (^done)(NSString *path, NSError *e)) {
	NSString *path = captureName(@"PS5 Clip ", @"mp4");
	NSError *e = nil;
	AVAssetWriter *w = [AVAssetWriter assetWriterWithURL:[NSURL fileURLWithPath:path] fileType:AVFileTypeMPEG4 error:&e];
	if (!w) {
		done(nil, e);
		return;
	}
	double first = v.firstObject->pts, last = v.lastObject->pts + v.lastObject->step;
	AVAssetWriterInput *vi = [AVAssetWriterInput assetWriterInputWithMediaType:AVMediaTypeVideo outputSettings:nil sourceFormatHint:vf],
	                   *ai = nil;
	[w addInput:vi];
	NSMutableData *pcm = [NSMutableData new];
	size_t fb = 2 * ch; // continuous track: gaps stay silent
	if (af && a.count) {
		for (Chunk *c in a) {
			double due = first + (double)(pcm.length / fb) / rate, gap = c->pts - due;
			if (c->pts > last) break;
			if (gap < -0.04 || (!pcm.length && gap < 0)) continue;
			if (gap > 0.04 || !pcm.length) [pcm increaseLengthBy:llround(gap * rate) * fb];
			[pcm appendData:c->d];
		}
		ai = [AVAssetWriterInput assetWriterInputWithMediaType:AVMediaTypeAudio
		                                        outputSettings:@{
			                                        AVFormatIDKey : @(kAudioFormatMPEG4AAC),
			                                        AVSampleRateKey : @(rate),
			                                        AVNumberOfChannelsKey : @(ch),
			                                        AVEncoderBitRateKey : @(ch > 1 ? 256000 : 128000)
		                                        }];
		[w addInput:ai];
	}
	if (![w startWriting]) {
		done(nil, w.error);
		return;
	}
	[w startSessionAtSourceTime:CMTimeMakeWithSeconds(first, 90000)];
	dispatch_group_t g = dispatch_group_create();
	__block NSUInteger i = 0;
	__block double lp = first - 1;
	__block BOOL vEnd = NO, aEnd = NO;
	__block size_t pos = 0;
	CFRetain(vf);
	if (af) CFRetain(af);
	dispatch_group_enter(g);
	[vi requestMediaDataWhenReadyOnQueue:dispatch_queue_create("clip.v", DISPATCH_QUEUE_SERIAL)
	                          usingBlock:^{
		                          while (!vEnd && vi.readyForMoreMediaData) {
			                          if (i >= v.count || w.status != AVAssetWriterStatusWriting) {
				                          vEnd = YES;
				                          [vi markAsFinished];
				                          dispatch_group_leave(g);
				                          break;
			                          }
			                          Chunk *c = v[i++];
			                          size_t sz = c->d.length;
			                          CMBlockBufferRef bb = NULL;
			                          CMSampleBufferRef sb = NULL;
			                          lp = MAX(c->pts, lp + 0.002);
			                          CMSampleTimingInfo ti = {CMTimeMakeWithSeconds(c->step, 90000), CMTimeMakeWithSeconds(lp, 90000),
			                                                   kCMTimeInvalid};
			                          if (CMBlockBufferCreateWithMemoryBlock(NULL, NULL, sz, NULL, NULL, 0, sz,
			                                                                 kCMBlockBufferAssureMemoryNowFlag, &bb))
				                          continue;
			                          CMBlockBufferReplaceDataBytes(c->d.bytes, bb, 0, sz);
			                          if (!CMSampleBufferCreateReady(NULL, bb, vf, 1, 1, &ti, 1, &sz, &sb)) {
				                          if (!c->key)
					                          CFDictionarySetValue((CFMutableDictionaryRef)CFArrayGetValueAtIndex(
					                                                   CMSampleBufferGetSampleAttachmentsArray(sb, true), 0),
					                                               kCMSampleAttachmentKey_NotSync, kCFBooleanTrue);
				                          [vi appendSampleBuffer:sb];
				                          CFRelease(sb);
			                          }
			                          CFRelease(bb);
		                          }
	                          }];
	if (ai) {
		dispatch_group_enter(g);
		[ai requestMediaDataWhenReadyOnQueue:dispatch_queue_create("clip.a", DISPATCH_QUEUE_SERIAL)
		                          usingBlock:^{
			                          while (!aEnd && ai.readyForMoreMediaData) {
				                          size_t n = MIN(pcm.length / fb - pos, (size_t)rate / 10);
				                          if (!n || w.status != AVAssetWriterStatusWriting) {
					                          aEnd = YES;
					                          [ai markAsFinished];
					                          dispatch_group_leave(g);
					                          break;
				                          }
				                          CMBlockBufferRef bb = NULL;
				                          CMSampleBufferRef sb = NULL;
				                          if (!CMBlockBufferCreateWithMemoryBlock(NULL, NULL, n * fb, NULL, NULL, 0, n * fb,
				                                                                  kCMBlockBufferAssureMemoryNowFlag, &bb)) {
					                          CMBlockBufferReplaceDataBytes((const char *)pcm.bytes + pos * fb, bb, 0, n * fb);
					                          if (!CMAudioSampleBufferCreateReadyWithPacketDescriptions(
					                                  NULL, bb, af, n, CMTimeAdd(CMTimeMakeWithSeconds(first, rate), CMTimeMake(pos, rate)),
					                                  NULL, &sb)) {
						                          [ai appendSampleBuffer:sb];
						                          CFRelease(sb);
					                          }
					                          CFRelease(bb);
				                          }
				                          pos += n;
			                          }
		                          }];
	}
	dispatch_group_notify(g, dispatch_get_global_queue(QOS_CLASS_USER_INITIATED, 0), ^{
		CFRelease(vf);
		if (af) CFRelease(af);
		if (w.status != AVAssetWriterStatusWriting) {
			done(path, w.error ?: [NSError errorWithDomain:@"ConsoleShift" code:1 userInfo:nil]);
			return;
		}
		[w finishWritingWithCompletionHandler:^{ done(path, w.status == AVAssetWriterStatusCompleted ? nil : w.error); }];
	});
}
