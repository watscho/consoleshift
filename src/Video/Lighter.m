#import "Lighter.h"
#import <AVFoundation/AVFoundation.h>
#include <stdatomic.h>

#define RATE 5e6 // bits per second for 720p at 60 fps

@implementation Lighter {
	atomic_bool _stop;
}

- (void)cancel {
	atomic_store(&_stop, true);
}

- (void)copy:(NSString *)from to:(NSString *)to done:(void (^)(BOOL, NSError *))done {
	void (^end)(NSError *) = ^(NSError *e) {
		BOOL stop = atomic_load(&self->_stop);
		if (e || stop) [NSFileManager.defaultManager removeItemAtPath:to error:nil];
		dispatch_async(dispatch_get_main_queue(), ^{ done(!e && !stop, stop ? nil : e); });
	};
	AVURLAsset *a = [AVURLAsset assetWithURL:[NSURL fileURLWithPath:from]];
	[a loadTracksWithMediaType:AVMediaTypeVideo
	         completionHandler:^(NSArray<AVAssetTrack *> *v, NSError *e) {
		         if (!v.count) {
			         end(e ?: [NSError errorWithDomain:@"ConsoleShift" code:2 userInfo:nil]);
			         return;
		         }
		         [a loadTracksWithMediaType:AVMediaTypeAudio
		                  completionHandler:^(NSArray<AVAssetTrack *> *s, NSError *e) {
			                  [AVMutableVideoComposition videoCompositionWithPropertiesOfAsset:a
			                                                                 completionHandler:^(AVMutableVideoComposition *c, NSError *e) {
				                                                                 if (c)
					                                                                 [self asset:a
					                                                                       video:v[0]
					                                                                       sound:s.firstObject
					                                                                       shape:c
					                                                                          to:to
					                                                                         end:end];
				                                                                 else
					                                                                 end(e);
			                                                                 }];
		                  }];
	         }];
}

- (void)asset:(AVAsset *)a
        video:(AVAssetTrack *)v
        sound:(AVAssetTrack *)s
        shape:(AVMutableVideoComposition *)c
           to:(NSString *)to
          end:(void (^)(NSError *))end {
	CGSize z = v.naturalSize;
	double k = MIN(1, 720 / z.height), fps = v.nominalFrameRate > 45 ? 60 : 30, len = MAX(CMTimeGetSeconds(a.duration), 0.1);
	int w = (int)lround(z.width * k / 2) * 2, h = (int)lround(z.height * k / 2) * 2;
	c.renderSize = CGSizeMake(w, h);
	c.frameDuration = CMTimeMake(1, fps);
	AVMutableVideoCompositionLayerInstruction *l = [AVMutableVideoCompositionLayerInstruction
	    videoCompositionLayerInstructionWithAssetTrack:v];
	[l setTransform:CGAffineTransformMakeScale(w / z.width, h / z.height) atTime:kCMTimeZero];
	AVMutableVideoCompositionInstruction *all = [AVMutableVideoCompositionInstruction videoCompositionInstruction];
	all.timeRange = CMTimeRangeMake(kCMTimeZero, a.duration);
	all.layerInstructions = @[ l ];
	c.instructions = @[ all ];
	c.colorPrimaries = AVVideoColorPrimaries_ITU_R_709_2; // HDR becomes ordinary colours: chats show HDR pale
	c.colorTransferFunction = AVVideoTransferFunction_ITU_R_709_2;
	c.colorYCbCrMatrix = AVVideoYCbCrMatrix_ITU_R_709_2;

	double rate = MAX(MIN(RATE * w * h * fps / (1280.0 * 720 * 60), v.estimatedDataRate), 1.5e6); // never heavier than the original

	NSError *e = nil;
	[NSFileManager.defaultManager removeItemAtPath:to error:nil];
	AVAssetReader *r = [AVAssetReader assetReaderWithAsset:a error:&e];
	AVAssetWriter *o = r ? [AVAssetWriter assetWriterWithURL:[NSURL fileURLWithPath:to] fileType:AVFileTypeMPEG4 error:&e] : nil;
	if (!o) {
		end(e);
		return;
	}
	o.shouldOptimizeForNetworkUse = YES; // starts playing before it has arrived completely
	AVAssetReaderVideoCompositionOutput *vo = [AVAssetReaderVideoCompositionOutput
	    assetReaderVideoCompositionOutputWithVideoTracks:@[ v ]
	                                       videoSettings:@{
		                                       (id)kCVPixelBufferPixelFormatTypeKey : @(kCVPixelFormatType_420YpCbCr8BiPlanarVideoRange)
	                                       }];
	vo.videoComposition = c;
	vo.alwaysCopiesSampleData = NO;
	AVAssetWriterInput *vi = [AVAssetWriterInput assetWriterInputWithMediaType:AVMediaTypeVideo
	                                                            outputSettings:@{
		                                                            AVVideoCodecKey : AVVideoCodecTypeH264,
		                                                            AVVideoWidthKey : @(w),
		                                                            AVVideoHeightKey : @(h),
		                                                            AVVideoColorPropertiesKey : @{
			                                                            AVVideoColorPrimariesKey : AVVideoColorPrimaries_ITU_R_709_2,
			                                                            AVVideoTransferFunctionKey : AVVideoTransferFunction_ITU_R_709_2,
			                                                            AVVideoYCbCrMatrixKey : AVVideoYCbCrMatrix_ITU_R_709_2
		                                                            },
		                                                            AVVideoCompressionPropertiesKey : @{
			                                                            AVVideoAverageBitRateKey : @(rate),
			                                                            AVVideoProfileLevelKey : AVVideoProfileLevelH264HighAutoLevel,
			                                                            AVVideoExpectedSourceFrameRateKey : @(fps),
			                                                            AVVideoMaxKeyFrameIntervalDurationKey : @2
		                                                            }
	                                                            }];
	[r addOutput:vo];
	[o addInput:vi];
	NSMutableArray<NSArray *> *pairs = [NSMutableArray arrayWithObject:@[ vo, vi ]];
	if (s) { // sound goes over as it is
		AVAssetReaderTrackOutput *so = [AVAssetReaderTrackOutput assetReaderTrackOutputWithTrack:s outputSettings:nil];
		AVAssetWriterInput *si = [AVAssetWriterInput
		    assetWriterInputWithMediaType:AVMediaTypeAudio
		                   outputSettings:nil
		                 sourceFormatHint:(__bridge CMFormatDescriptionRef)s.formatDescriptions.firstObject];
		[r addOutput:so];
		[o addInput:si];
		[pairs addObject:@[ so, si ]];
	}
	if (![r startReading] || ![o startWriting]) {
		end(r.error ?: o.error);
		return;
	}
	[o startSessionAtSourceTime:kCMTimeZero];
	dispatch_group_t g = dispatch_group_create();
	for (NSArray *p in pairs) {
		AVAssetReaderOutput *from = p[0];
		AVAssetWriterInput *into = p[1];
		BOOL video = into == vi;
		__block BOOL over = NO, fix = video;
		__block CMSampleBufferRef next = NULL;
		dispatch_group_enter(g);
		[into requestMediaDataWhenReadyOnQueue:dispatch_queue_create("lighter", DISPATCH_QUEUE_SERIAL)
		                            usingBlock:^{
			                            while (!over && into.readyForMoreMediaData) {
				                            CMSampleBufferRef b = next ?: atomic_load(&self->_stop) ? NULL : [from copyNextSampleBuffer];
				                            next = NULL;
				                            if (b && fix) { // macOS makes the first frame black or leaves it in HDR colours
					                            fix = NO;
					                            next = [from copyNextSampleBuffer];
					                            CMSampleBufferRef same = NULL;
					                            CMSampleTimingInfo t;
					                            if (next && !CMSampleBufferGetSampleTimingInfo(b, 0, &t) &&
					                                !CMSampleBufferCreateCopyWithNewTiming(NULL, next, 1, &t, &same)) {
						                            CFRelease(b);
						                            b = same;
					                            }
				                            }
				                            if (b && video)
					                            self->_progress = MIN(CMTimeGetSeconds(CMSampleBufferGetPresentationTimeStamp(b)) / len, 1);
				                            if (!b || ![into appendSampleBuffer:b]) {
					                            over = YES;
					                            [into markAsFinished];
					                            if (next) CFRelease(next);
					                            dispatch_group_leave(g);
				                            }
				                            if (b) CFRelease(b);
			                            }
		                            }];
	}
	dispatch_group_notify(g, dispatch_get_global_queue(QOS_CLASS_USER_INITIATED, 0), ^{
		if (atomic_load(&self->_stop) || r.status == AVAssetReaderStatusFailed || o.status != AVAssetWriterStatusWriting) {
			[r cancelReading];
			[o cancelWriting];
			end(r.error ?: o.error ?: [NSError errorWithDomain:@"ConsoleShift" code:3 userInfo:nil]);
			return;
		}
		[o finishWritingWithCompletionHandler:^{ end(o.status == AVAssetWriterStatusCompleted ? nil : o.error); }];
	});
}

@end
