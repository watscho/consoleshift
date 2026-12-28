#import "Sharper.h"
#import "Log.h"
#import <CoreVideo/CoreVideo.h>
#import <Metal/Metal.h>
#import <QuartzCore/QuartzCore.h>
#import <VideoToolbox/VideoToolbox.h>
#include <os/lock.h>

#define EDGE 1.2f // how much sharper: 0 is the enlarging alone

// Brightness is enlarged with the Lanczos filter, which keeps details better than the plain enlarging of macOS, and then made sharper.
// Neither step goes far beyond the values around, so letters and wires get no halo. Colour is only enlarged: the PS5 sends it at half the
// size anyway. The numbers keep their meaning, so ordinary and HDR pictures have the same colours as before. MetalFX and Apple's super
// resolution were tried: the first adds halos to letters, the second takes no more than 720p.
static NSString *const kShaders =
    @"#include <metal_stdlib>\n"
     "using namespace metal;\n"
     "kernel void enlarge(texture2d<float> in [[texture(0)]], texture2d<float, access::write> out [[texture(1)]],\n"
     "                    constant float *weights [[buffer(0)]], uint2 p [[thread_position_in_grid]]) {\n"
     "	constexpr sampler s(coord::normalized, address::clamp_to_edge);\n"
     "	constant float *x = weights + p.x * 8, *y = weights + (out.get_width() + p.y) * 8;\n" // six weights and the first of the six pixels
     "	float2 first = float2(x[6], y[6]) + 1, one = 1 / float2(in.get_width(), in.get_height());\n"
     "	float sum = 0, lo = 1, hi = 0;\n"
     "	for (int j = 0; j < 6; j += 2)\n"
     "		for (int i = 0; i < 6; i += 2) {\n"
     "			float4 v = in.gather(s, (first + float2(i, j)) * one);\n" // four pixels at once, the lower left first, then
                                                                          // counterclockwise
     "			sum += dot(v, float4(x[i] * y[j + 1], x[i + 1] * y[j + 1], x[i + 1] * y[j], x[i] * y[j]));\n"
     "			if (i == 2 && j == 2) lo = min(min(v.x, v.y), min(v.z, v.w)), hi = max(max(v.x, v.y), max(v.z, v.w));\n"
     "		}\n"
     "	out.write(mix(sum, clamp(sum, lo, hi), 0.6), p);\n"
     "}\n"
     "kernel void edges(texture2d<float> in [[texture(0)]], texture2d<float, access::write> out [[texture(1)]],\n"
     "                  constant float &k [[buffer(0)]], uint2 p [[thread_position_in_grid]]) {\n"
     "	int2 last = int2(in.get_width(), in.get_height()) - 1;\n"
     "	float y = in.read(p).r, lo = y, hi = y, sum = 0;\n"
     "	for (int j = -1; j < 2; j++)\n"
     "		for (int i = -1; i < 2; i++) {\n"
     "			if (!i && !j) continue;\n"
     "			float v = in.read(uint2(clamp(int2(p) + int2(i, j), int2(0), last))).r;\n"
     "			lo = min(lo, v);\n"
     "			hi = max(hi, v);\n"
     "			sum += i && j ? v : 2 * v;\n"
     "		}\n"
     "	out.write(clamp(y + k * (y - sum / 12), lo, hi), p);\n"
     "}\n"
     "kernel void colour(texture2d<float> in [[texture(0)]], texture2d<float, access::write> out [[texture(1)]],\n"
     "                   uint2 p [[thread_position_in_grid]]) {\n"
     "	constexpr sampler s(filter::linear, address::clamp_to_edge);\n"
     "	float2 a = float2(in.get_width(), in.get_height()), b = float2(out.get_width(), out.get_height());\n"
     "	float2 q = (float2(p) + 0.5) / b;\n"
     "	q.x = ((float(p.x) + 0.25) * a.x / b.x + 0.25) / a.x; // colour samples sit on the left of their pair of pixels\n"
     "	out.write(in.sample(s, q), p);\n"
     "}\n";

static void lanczos(float *w, size_t from, size_t to) { // for every pixel of the big picture along one side
	for (size_t p = 0; p < to; p++, w += 8) {
		double q = (p + 0.5) * from / to - 0.5, b = floor(q), all = 0;
		for (int i = 0; i < 6; i++) {
			double x = fabs(b + i - 2 - q) * M_PI;
			all += w[i] = x < 1e-3 ? 1 : 3 * sin(x) * sin(x / 3) / (x * x);
		}
		for (int i = 0; i < 6; i++) w[i] /= all;
		w[6] = b - 2;
	}
}

@interface Slot : NSObject { // a frame on its way
  @public
	CMSampleBufferRef out;
	Made made;
	BOOL done;
}
@end
@implementation Slot
- (void)dealloc {
	if (out) CFRelease(out);
}
@end

@interface Sharper ()
@property (atomic) BOOL broken;
@end

@implementation Sharper {
	id<MTLDevice> _dev;
	id<MTLCommandQueue> _queue;
	id<MTLComputePipelineState> _enlarge, _edges, _colour;
	id<MTLTexture> _mid;
	id<MTLBuffer> _weights;
	CVMetalTextureCacheRef _tex;
	CVPixelBufferPoolRef _pool;
	size_t _w, _h, _W, _H; // the scaler is made for these sizes
	OSType _kind;
	VTDecompressionSessionRef _vt;
	os_unfair_lock _lock;
	NSMutableArray<Slot *> *_line;
	dispatch_group_t _busy;
	int _errors;
	double _cost;
}

- (instancetype)init {
	self = [super init];
	_dev = MTLCreateSystemDefaultDevice();
	if (!_dev) return nil;
	_queue = [_dev newCommandQueue];
	NSError *e = nil;
	id<MTLLibrary> l = [_dev newLibraryWithSource:kShaders options:nil error:&e];
	_enlarge = [_dev newComputePipelineStateWithFunction:[l newFunctionWithName:@"enlarge"] error:&e];
	_edges = [_dev newComputePipelineStateWithFunction:[l newFunctionWithName:@"edges"] error:&e];
	_colour = [_dev newComputePipelineStateWithFunction:[l newFunctionWithName:@"colour"] error:&e];
	if (!_enlarge || !_edges || !_colour || CVMetalTextureCacheCreate(NULL, NULL, _dev, NULL, &_tex)) {
		LogLine(@"sharper picture not possible: %@", e);
		return nil;
	}
	_lock = OS_UNFAIR_LOCK_INIT;
	_line = [NSMutableArray new];
	_busy = dispatch_group_create();
	return self;
}
- (void)dealloc {
	if (_vt) {
		VTDecompressionSessionInvalidate(_vt);
		CFRelease(_vt);
	}
	if (_pool) CVPixelBufferPoolRelease(_pool);
	if (_tex) CFRelease(_tex);
}

- (double)cost {
	os_unfair_lock_lock(&_lock);
	double c = _cost;
	os_unfair_lock_unlock(&_lock);
	return c * 1000;
}

- (BOOL)decoderFor:(CMFormatDescriptionRef)f {
	if (_vt && VTDecompressionSessionCanAcceptFormatDescription(_vt, f)) return YES;
	if (_vt) {
		VTDecompressionSessionWaitForAsynchronousFrames(_vt);
		VTDecompressionSessionInvalidate(_vt);
		CFRelease(_vt);
		_vt = NULL;
	}
	NSString *t = (__bridge NSString *)CMFormatDescriptionGetExtension(f, kCMFormatDescriptionExtension_TransferFunction);
	BOOL deep = [t isEqual:(id)kCMFormatDescriptionTransferFunction_SMPTE_ST_2084_PQ] ||
	            [t isEqual:(id)kCMFormatDescriptionTransferFunction_ITU_R_2100_HLG];
	NSDictionary *want = @{
		(id)kCVPixelBufferPixelFormatTypeKey :
		    @(deep ? kCVPixelFormatType_420YpCbCr10BiPlanarVideoRange : kCVPixelFormatType_420YpCbCr8BiPlanarVideoRange),
		(id)kCVPixelBufferMetalCompatibilityKey : @YES,
		(id)kCVPixelBufferIOSurfacePropertiesKey : @{}
	};
	OSStatus st = VTDecompressionSessionCreate(NULL, f, NULL, (__bridge CFDictionaryRef)want, NULL, &_vt);
	if (st) {
		LogLine(@"sharper picture: no decoder, %d", (int)st);
		return NO;
	}
	VTSessionSetProperty(_vt, kVTDecompressionPropertyKey_RealTime, kCFBooleanTrue);
	return YES;
}

- (BOOL)push:(CMSampleBufferRef)sb number:(int)n enlarge:(BOOL)yes {
	if (![self decoderFor:CMSampleBufferGetFormatDescription(sb)]) return NO;
	Slot *s = [Slot new];
	s->made.number = n;
	os_unfair_lock_lock(&_lock);
	[_line addObject:s];
	os_unfair_lock_unlock(&_lock);
	dispatch_group_enter(_busy);
	double t0 = CACurrentMediaTime();
	BOOL now = NO; // draw at once, without a time
	CFArrayRef at = CMSampleBufferGetSampleAttachmentsArray(sb, false);
	if (at) now = CFDictionaryContainsKey(CFArrayGetValueAtIndex(at, 0), kCMSampleAttachmentKey_DisplayImmediately);
	CMSampleTimingInfo ti;
	CMSampleBufferGetSampleTimingInfo(sb, 0, &ti);
	OSStatus st = VTDecompressionSessionDecodeFrameWithOutputHandler(
	    _vt, sb, kVTDecodeFrame_EnableAsynchronousDecompression, NULL,
	    ^(OSStatus bad, VTDecodeInfoFlags fl, CVImageBufferRef im, CMTime pts, CMTime dur) {
		    if (bad || !im) {
			    if (!self.broken && self->_errors++ < 20) LogLine(@"sharper picture: frame not decoded, %d", (int)bad);
			    self.broken = YES;
			    [self end:s with:NULL time:ti now:now since:0];
			    return;
		    }
		    self.broken = NO;
		    s->made.decode = CACurrentMediaTime() - t0;
		    if (![self draw:im yes:yes done:^(CVPixelBufferRef big) { [self end:s with:big time:ti now:now since:t0]; }])
			    [self end:s with:im time:ti now:now since:t0];
	    });
	if (st) [self end:s with:NULL time:ti now:now since:0];
	return st != kVTInvalidSessionErr;
}

- (void)end:(Slot *)s with:(CVPixelBufferRef)im time:(CMSampleTimingInfo)ti now:(BOOL)now since:(double)t0 {
	CMSampleBufferRef out = NULL;
	CMVideoFormatDescriptionRef f = NULL;
	if (im && !CMVideoFormatDescriptionCreateForImageBuffer(NULL, im, &f)) {
		CMSampleBufferCreateReadyWithImageBuffer(NULL, im, f, &ti, &out);
		CFRelease(f);
	}
	if (out && now)
		CFDictionarySetValue((CFMutableDictionaryRef)CFArrayGetValueAtIndex(CMSampleBufferGetSampleAttachmentsArray(out, true), 0),
		                     kCMSampleAttachmentKey_DisplayImmediately, kCFBooleanTrue);
	double cost = CACurrentMediaTime() - t0;
	os_unfair_lock_lock(&_lock);
	s->out = out;
	if (cost - s->made.decode > 0.0002) s->made.draw = cost - s->made.decode; // less is only the way from one queue to the next
	s->done = YES;
	if (t0) _cost += (cost - _cost) * (_cost ? 0.05 : 1);
	os_unfair_lock_unlock(&_lock);
	dispatch_group_leave(_busy);
	if (self.ready) self.ready();
}

- (CMSampleBufferRef)take:(Made *)m {
	CMSampleBufferRef sb = NULL;
	os_unfair_lock_lock(&_lock);
	while (!sb && _line.count && _line[0]->done) {
		sb = _line[0]->out;
		_line[0]->out = NULL;
		*m = _line[0]->made;
		[_line removeObjectAtIndex:0];
	}
	os_unfair_lock_unlock(&_lock);
	return sb;
}

- (void)finish {
	if (_vt) VTDecompressionSessionWaitForAsynchronousFrames(_vt);
	dispatch_group_wait(_busy, dispatch_time(DISPATCH_TIME_NOW, NSEC_PER_SEC));
}

- (void)clear {
	[self finish];
	CMSampleBufferRef sb;
	Made m;
	while ((sb = [self take:&m])) CFRelease(sb);
}

// ---- Drawing, on the decoder's thread: frames come one by one

- (BOOL)sizes:(CVPixelBufferRef)im {
	size_t w = CVPixelBufferGetWidth(im), h = CVPixelBufferGetHeight(im);
	OSType kind = CVPixelBufferGetPixelFormatType(im);
	CGSize t = self.target;
	double k = MIN(MIN(t.width / w, t.height / h), 3);
	if (k < 1.05) return NO; // nothing to enlarge
	size_t W = lround(w * k / 2) * 2, H = lround(h * k / 2) * 2;
	if (_pool && w == _w && h == _h && W == _W && H == _H && kind == _kind) return YES;
	_w = w, _h = h, _W = W, _H = H, _kind = kind;
	MTLPixelFormat one = kind == kCVPixelFormatType_420YpCbCr10BiPlanarVideoRange ? MTLPixelFormatR16Unorm : MTLPixelFormatR8Unorm;
	MTLTextureDescriptor *m = [MTLTextureDescriptor texture2DDescriptorWithPixelFormat:one width:W height:H mipmapped:NO];
	m.usage = MTLTextureUsageShaderRead | MTLTextureUsageShaderWrite;
	m.storageMode = MTLStorageModePrivate;
	_mid = [_dev newTextureWithDescriptor:m];
	_weights = [_dev newBufferWithLength:(W + H) * 8 * sizeof(float) options:MTLResourceStorageModeShared];
	if (_weights) {
		lanczos(_weights.contents, w, W);
		lanczos((float *)_weights.contents + W * 8, h, H);
	}
	if (_pool) CVPixelBufferPoolRelease(_pool);
	_pool = NULL;
	NSDictionary *b = @{
		(id)kCVPixelBufferPixelFormatTypeKey : @(kind),
		(id)kCVPixelBufferWidthKey : @(W),
		(id)kCVPixelBufferHeightKey : @(H),
		(id)kCVPixelBufferMetalCompatibilityKey : @YES,
		(id)kCVPixelBufferIOSurfacePropertiesKey : @{}
	};
	if (!_mid || !_weights || CVPixelBufferPoolCreate(NULL, NULL, (__bridge CFDictionaryRef)b, &_pool)) return NO;
	CVMetalTextureCacheFlush(_tex, 0);
	LogLine(@"sharper picture: %zux%zu to %zux%zu", w, h, W, H);
	return YES;
}

- (CVMetalTextureRef)plane:(size_t)n of:(CVPixelBufferRef)im write:(BOOL)write CF_RETURNS_RETAINED {
	BOOL deep = _kind == kCVPixelFormatType_420YpCbCr10BiPlanarVideoRange;
	MTLPixelFormat f = n ? (deep ? MTLPixelFormatRG16Unorm : MTLPixelFormatRG8Unorm)
	                     : (deep ? MTLPixelFormatR16Unorm : MTLPixelFormatR8Unorm);
	NSDictionary *a = @{(id)kCVMetalTextureUsage : @(write ? MTLTextureUsageShaderWrite : MTLTextureUsageShaderRead)};
	CVMetalTextureRef t = NULL;
	CVMetalTextureCacheCreateTextureFromImage(NULL, _tex, im, (__bridge CFDictionaryRef)a, f, CVPixelBufferGetWidthOfPlane(im, n),
	                                          CVPixelBufferGetHeightOfPlane(im, n), n, &t);
	return t;
}

- (BOOL)draw:(CVPixelBufferRef)im yes:(BOOL)yes done:(void (^)(CVPixelBufferRef big))done {
	if (!yes || ![self sizes:im]) return NO;
	CVPixelBufferRef big = NULL;
	if (CVPixelBufferPoolCreatePixelBuffer(NULL, _pool, &big)) return NO;
	CFDictionaryRef colours = CVBufferCopyAttachments(im, kCVAttachmentMode_ShouldPropagate); // what the numbers mean, HDR data included
	if (colours) {
		CVBufferSetAttachments(big, colours, kCVAttachmentMode_ShouldPropagate);
		CFRelease(colours);
	}
	CVBufferRemoveAttachment(big, kCVImageBufferCleanApertureKey); // it is given in pixels of the small picture
	CVMetalTextureRef t[4] = {[self plane:0 of:im write:NO], [self plane:1 of:im write:NO], [self plane:0 of:big write:YES],
	                          [self plane:1 of:big write:YES]};
	id<MTLCommandBuffer> b = t[0] && t[1] && t[2] && t[3] ? [_queue commandBuffer] : nil;
	if (b) {
		id<MTLComputeCommandEncoder> c = [b computeCommandEncoder];
		float k = EDGE;
		MTLSize whole = MTLSizeMake(_W, _H, 1), half = MTLSizeMake(_W / 2, _H / 2, 1), group = MTLSizeMake(16, 16, 1);
		[c setComputePipelineState:_enlarge];
		[c setTexture:CVMetalTextureGetTexture(t[0]) atIndex:0];
		[c setTexture:_mid atIndex:1];
		[c setBuffer:_weights offset:0 atIndex:0];
		[c dispatchThreads:whole threadsPerThreadgroup:group];
		[c setComputePipelineState:_edges];
		[c setTexture:_mid atIndex:0];
		[c setTexture:CVMetalTextureGetTexture(t[2]) atIndex:1];
		[c setBytes:&k length:sizeof k atIndex:0];
		[c dispatchThreads:whole threadsPerThreadgroup:group];
		[c setComputePipelineState:_colour];
		[c setTexture:CVMetalTextureGetTexture(t[1]) atIndex:0];
		[c setTexture:CVMetalTextureGetTexture(t[3]) atIndex:1];
		[c dispatchThreads:half threadsPerThreadgroup:group];
		[c endEncoding];
		CVPixelBufferRetain(im);
		CVMetalTextureRef k0 = t[0], k1 = t[1], k2 = t[2], k3 = t[3];
		[b addCompletedHandler:^(id<MTLCommandBuffer> x) {
			done(x.status == MTLCommandBufferStatusCompleted ? big : im);
			CFRelease(k0);
			CFRelease(k1);
			CFRelease(k2);
			CFRelease(k3);
			CVPixelBufferRelease(big);
			CVPixelBufferRelease(im);
		}];
		[b commit];
		return YES;
	}
	for (int i = 0; i < 4; i++)
		if (t[i]) CFRelease(t[i]);
	CVPixelBufferRelease(big);
	return NO;
}

@end
