#import "Screen.h"
#import "Log.h"
#import <Metal/Metal.h>
#include <os/lock.h>

#define WAITING 8     // frames that may wait for their time, more than fit into 0.05 s
#define QUEUED 0.02   // a picture that is on the screen later than that after it was handed over waited for another one
#define LOOK 60       // so many in a row, then one is left out and the next ones do not wait any more
#define AGAIN_FIRST 5 // seconds until it is tried again. If it did not help, each time twice as long

static NSString *const kShaders =
    @"#include <metal_stdlib>\n"
     "using namespace metal;\n"
     "struct Corner { float4 at [[position]]; float2 q; };\n"
     "struct Colours { float4 from, red, green, blue; float shift; };\n"
     "vertex Corner whole(uint n [[vertex_id]]) {\n" // one triangle that covers everything
     "	float2 q = float2((n << 1) & 2, n & 2);\n"
     "	return {float4(q.x * 2 - 1, 1 - q.y * 2, 0, 1), q};\n"
     "}\n"
     "fragment float4 picture(Corner c [[stage_in]], texture2d<float> light [[texture(0)]], texture2d<float> colour [[texture(1)]],\n"
     "                        constant Colours &k [[buffer(0)]]) {\n"
     "	constexpr sampler s(filter::linear, address::clamp_to_edge);\n"
     "	float4 v = float4(light.sample(s, c.q).r, colour.sample(s, c.q + float2(k.shift, 0)).rg, 1) - k.from;\n"
     "	return float4(dot(v, k.red), dot(v, k.green), dot(v, k.blue), 1);\n"
     "}\n";

typedef struct {
	float from[4], red[4], green[4], blue[4], shift, rest[3];
} Colours;

@interface Waiting : NSObject { // a frame until it is on the screen
  @public
	CVPixelBufferRef im;
	int number;
	double due, begun, given; // given: handed over to the screen
}
@end
@implementation Waiting
- (void)dealloc {
	CVPixelBufferRelease(im);
}
@end

@interface Screen ()
@property (atomic) BOOL ready, on;
@end

@implementation Screen {
	CAMetalLayer *_to; // the layer again, for the queue: `renew` may just be changing it
	id<MTLDevice> _dev;
	id<MTLCommandQueue> _queue;
	id<MTLRenderPipelineState> _draw;
	CVMetalTextureCacheRef _tex;
	dispatch_queue_t _q;
	dispatch_source_t _alarm; // the time of the next frame
	os_unfair_lock _lock;
	NSMutableArray<Waiting *> *_line;
	CVPixelBufferRef _shown;
	CGSize _wish, _fits; // the size the layer has, and the one the pictures are drawn in
	_Atomic int _left;
	BOOL _asked, _leave;
	int _drawn, _turn; // turn: counts the changes between the two pictures, so that a late order to hide does nothing
	NSString *_kind;   // how the last picture meant its colours
	Colours _colours;
	// pictures that wait for one another in front of the screen, see `judge:`
	double _least, _before, _next, _pause;
	int _n;
}

- (instancetype)init {
	self = [super init];
	_layer = _to = [self fresh];
	_layer.hidden = YES;
	_q = dispatch_queue_create("screen", dispatch_queue_attr_make_with_qos_class(DISPATCH_QUEUE_SERIAL, QOS_CLASS_USER_INTERACTIVE, 0));
	_lock = OS_UNFAIR_LOCK_INIT;
	_line = [NSMutableArray new];
	_pause = AGAIN_FIRST;
	_least = 9;
	return self;
}
- (void)dealloc {
	if (_alarm) dispatch_source_cancel(_alarm);
	CVPixelBufferRelease(_shown);
	if (_tex) CFRelease(_tex);
}
- (CAMetalLayer *)fresh {
	CAMetalLayer *l = [CAMetalLayer layer];
	l.opaque = YES;
	l.framebufferOnly = YES;
	l.pixelFormat = MTLPixelFormatBGRA8Unorm;
	l.maximumDrawableCount = 3; // one on the screen, one on its way, one to draw into. With two the drawing has to wait for the screen
	return l;
}

// Once a layer comes back to a window it was in before, macOS shows its pictures but does not say when any more. Then nobody knows the real
// delay, and `judge:` sees no queue. A new layer has no past.
- (CAMetalLayer *)renew {
	CAMetalLayer *l = [self fresh], *was = _layer;
	l.hidden = was.hidden;
	l.contentsScale = was.contentsScale;
	l.frame = was.frame;
	_layer = l;
	dispatch_async(_q, ^{
		l.device = self->_dev;
		self->_to = l;
		self->_fits = CGSizeZero; // `fit:` sets size and colours again
		self->_kind = nil;
		BOOL on = self.on;
		if (on && self->_shown) [self again];
		dispatch_async(dispatch_get_main_queue(), ^{ l.hidden = !on; }); // it may have changed on the way here
	});
	return l;
}

- (void)again { // the last picture once more
	Waiting *w = [Waiting new];
	w->im = CVPixelBufferRetain(_shown);
	[self draw:w];
}

- (int)skipped {
	return _left;
}

- (void)prepare {
	dispatch_async(_q, ^{
		if (self->_asked) return;
		self->_asked = YES;
		[self open];
	});
}
- (void)open {
	_dev = MTLCreateSystemDefaultDevice();
	NSError *e = nil;
	id<MTLLibrary> l = [_dev newLibraryWithSource:kShaders options:nil error:&e];
	MTLRenderPipelineDescriptor *p = [MTLRenderPipelineDescriptor new];
	p.vertexFunction = [l newFunctionWithName:@"whole"];
	p.fragmentFunction = [l newFunctionWithName:@"picture"];
	p.colorAttachments[0].pixelFormat = _to.pixelFormat;
	if (p.vertexFunction && p.fragmentFunction) _draw = [_dev newRenderPipelineStateWithDescriptor:p error:&e];
	_queue = [_dev newCommandQueue];
	if (!_draw || !_queue || CVMetalTextureCacheCreate(NULL, NULL, _dev, NULL, &_tex)) {
		LogLine(@"quick picture not possible: %@", e.localizedDescription ?: @"-");
		return;
	}
	_to.device = _dev;
	_alarm = dispatch_source_create(DISPATCH_SOURCE_TYPE_TIMER, 0, DISPATCH_TIMER_STRICT, _q);
	__weak Screen *me = self;
	dispatch_source_set_event_handler(_alarm, ^{ [me pump]; });
	dispatch_source_set_timer(_alarm, DISPATCH_TIME_FOREVER, DISPATCH_TIME_FOREVER, 0);
	dispatch_resume(_alarm);
	self.ready = YES;
}

- (BOOL)takes:(CVPixelBufferRef)im {
	OSType t = im ? CVPixelBufferGetPixelFormatType(im) : 0;
	return self.ready && (t == kCVPixelFormatType_420YpCbCr8BiPlanarVideoRange || t == kCVPixelFormatType_420YpCbCr8BiPlanarFullRange);
}

- (CGSize)size {
	os_unfair_lock_lock(&_lock);
	CGSize z = _wish;
	os_unfair_lock_unlock(&_lock);
	return z;
}
- (void)setSize:(CGSize)z {
	os_unfair_lock_lock(&_lock);
	_wish = z;
	os_unfair_lock_unlock(&_lock);
	dispatch_async(_q, ^{ // a picture that stands still has to fit too
		if (self.on && self->_shown && !CGSizeEqualToSize(self.size, self->_fits)) [self again];
	});
}

- (CVPixelBufferRef)copyShown {
	os_unfair_lock_lock(&_lock);
	CVPixelBufferRef im = CVPixelBufferRetain(_shown);
	os_unfair_lock_unlock(&_lock);
	return im;
}

- (void)show:(CVPixelBufferRef)im number:(int)n at:(double)due {
	Waiting *w = [Waiting new];
	w->im = CVPixelBufferRetain(im);
	w->number = n;
	w->due = due;
	os_unfair_lock_lock(&_lock);
	[_line addObject:w];
	if (_line.count > WAITING) {
		[_line removeObjectAtIndex:0];
		_left++;
	}
	os_unfair_lock_unlock(&_lock);
	dispatch_async(_q, ^{ [self pump]; });
}

- (Waiting *)take { // the newest frame whose time has come. Older ones would only hold it up
	double now = CACurrentMediaTime(), next = 0;
	Waiting *w = nil;
	os_unfair_lock_lock(&_lock);
	while (_line.count && _line[0]->due <= now + 0.0002) {
		if (w) _left++;
		w = _line[0];
		[_line removeObjectAtIndex:0];
	}
	if (_line.count) next = _line[0]->due - now;
	os_unfair_lock_unlock(&_lock);
	if (next) dispatch_source_set_timer(_alarm, dispatch_time(DISPATCH_TIME_NOW, next * NSEC_PER_SEC), DISPATCH_TIME_FOREVER, 0);
	return w;
}

- (void)pump {
	Waiting *w = [self take];
	if (!w) return;
	if (_leave) {
		_leave = NO;
		_left++;
		return;
	}
	[self draw:w];
}

- (void)draw:(Waiting *)w {
	double t0 = CACurrentMediaTime();
	[self fit:w->im];
	id<CAMetalDrawable> d = [_to nextDrawable]; // waits if two pictures are on their way already, and up to a second without a screen
	Waiting *newer = CACurrentMediaTime() - t0 > 0.001 ? [self take] : nil; // meanwhile another one may have come
	if (newer) {
		_left++;
		w = newer;
	}
	w->begun = CACurrentMediaTime();
	os_unfair_lock_lock(&_lock);
	CVPixelBufferRef was = _shown;
	_shown = CVPixelBufferRetain(w->im);
	os_unfair_lock_unlock(&_lock);
	CVPixelBufferRelease(was);
	CVMetalTextureRef light = [self plane:0 of:w->im], colour = [self plane:1 of:w->im];
	id<MTLCommandBuffer> b = d && light && colour ? [_queue commandBuffer] : nil;
	if (!b) {
		if (light) CFRelease(light);
		if (colour) CFRelease(colour);
		return;
	}
	[self paint:CVMetalTextureGetTexture(light) and:CVMetalTextureGetTexture(colour) on:d.texture with:b];
	__weak Screen *me = self;
	[d addPresentedHandler:^(id<MTLDrawable> p) { [me seen:w at:p.presentedTime]; }];
	[b addCompletedHandler:^(id<MTLCommandBuffer> done) {
		double t = CACurrentMediaTime();
		CFRelease(light);
		CFRelease(colour);
		Screen *s = me;
		if (s.told) s.told((Drawn){.number = w->number, .draw = t - w->begun});
	}];
	w->given = CACurrentMediaTime();
	[b presentDrawable:d];
	[b commit];
	if (++_drawn == 2) [self front:YES]; // the second one, or an old picture could be seen for a moment
}

- (void)paint:(id<MTLTexture>)light and:(id<MTLTexture>)colour on:(id<MTLTexture>)to with:(id<MTLCommandBuffer>)b {
	MTLRenderPassDescriptor *r = [MTLRenderPassDescriptor renderPassDescriptor];
	r.colorAttachments[0].texture = to;
	r.colorAttachments[0].loadAction = MTLLoadActionClear;
	r.colorAttachments[0].storeAction = MTLStoreActionStore;
	r.colorAttachments[0].clearColor = MTLClearColorMake(0, 0, 0, 1);
	id<MTLRenderCommandEncoder> c = [b renderCommandEncoderWithDescriptor:r];
	double W = to.width, H = to.height, w = light.width, h = light.height, k = MIN(W / w, H / h);
	[c setViewport:(MTLViewport){round((W - w * k) / 2), round((H - h * k) / 2), round(w * k), round(h * k), 0, 1}];
	[c setRenderPipelineState:_draw];
	[c setFragmentTexture:light atIndex:0];
	[c setFragmentTexture:colour atIndex:1];
	[c setFragmentBytes:&_colours length:sizeof _colours atIndex:0];
	[c drawPrimitives:MTLPrimitiveTypeTriangle vertexStart:0 vertexCount:3];
	[c endEncoding];
}

#ifdef CONSOLESHIFT_TESTS
- (NSData *)pixels:(CVPixelBufferRef)im { // blue, green, red and nothing, from the top left
	size_t w = CVPixelBufferGetWidth(im), h = CVPixelBufferGetHeight(im);
	NSMutableData *d = [NSMutableData dataWithLength:w * h * 4];
	dispatch_sync(_q, ^{
		if (!self.ready) return;
		[self fit:im];
		MTLTextureDescriptor *t = [MTLTextureDescriptor texture2DDescriptorWithPixelFormat:self->_to.pixelFormat
		                                                                             width:w
		                                                                            height:h
		                                                                         mipmapped:NO];
		t.usage = MTLTextureUsageRenderTarget | MTLTextureUsageShaderRead;
		id<MTLTexture> to = [self->_dev newTextureWithDescriptor:t];
		CVMetalTextureRef light = [self plane:0 of:im], colour = [self plane:1 of:im];
		id<MTLCommandBuffer> b = [self->_queue commandBuffer];
		[self paint:CVMetalTextureGetTexture(light) and:CVMetalTextureGetTexture(colour) on:to with:b];
		[b commit];
		[b waitUntilCompleted];
		[to getBytes:d.mutableBytes bytesPerRow:w * 4 fromRegion:MTLRegionMake2D(0, 0, w, h) mipmapLevel:0];
		if (light) CFRelease(light);
		if (colour) CFRelease(colour);
	});
	return d;
}
#endif

- (CVMetalTextureRef)plane:(size_t)n of:(CVPixelBufferRef)im CF_RETURNS_RETAINED {
	CVMetalTextureRef t = NULL;
	CVMetalTextureCacheCreateTextureFromImage(NULL, _tex, im, NULL, n ? MTLPixelFormatRG8Unorm : MTLPixelFormatR8Unorm,
	                                          CVPixelBufferGetWidthOfPlane(im, n), CVPixelBufferGetHeightOfPlane(im, n), n, &t);
	return t;
}

// ---- The size and what the numbers of a picture mean

- (void)fit:(CVPixelBufferRef)im {
	CGSize z = self.size;
	if (z.width < 1 || z.height < 1) z = CGSizeMake(CVPixelBufferGetWidth(im), CVPixelBufferGetHeight(im));
	NSDictionary *a = CFBridgingRelease(CVBufferCopyAttachments(im, kCVAttachmentMode_ShouldPropagate));
	NSString *matrix = a[(id)kCVImageBufferYCbCrMatrixKey];
	BOOL wide = CVPixelBufferGetPixelFormatType(im) == kCVPixelFormatType_420YpCbCr8BiPlanarFullRange;
	NSString *kind = [NSString
	    stringWithFormat:@"%@ %@ %@ %d", matrix, a[(id)kCVImageBufferColorPrimariesKey], a[(id)kCVImageBufferTransferFunctionKey], wide];
	BOOL same = [kind isEqual:_kind];
	if (same && CGSizeEqualToSize(z, _fits)) return;
	[CATransaction begin];
	[CATransaction setDisableActions:YES];
	_fits = _to.drawableSize = z;
	if (!same) {
		CGColorSpaceRef s = CVImageBufferCreateColorSpaceFromAttachments((__bridge CFDictionaryRef)a); // the same one macOS would use
		if (!s) s = CGColorSpaceCreateWithName(kCGColorSpaceITUR_709);
		_to.colorspace = s;
		CGColorSpaceRelease(s);
	}
	[CATransaction commit];
	if (same) return;
	_kind = kind;
	BOOL old = [matrix isEqual:(id)kCVImageBufferYCbCrMatrix_ITU_R_601_4], big = [matrix isEqual:(id)kCVImageBufferYCbCrMatrix_ITU_R_2020];
	float kr = old   ? 0.299f
	           : big ? 0.2627f
	                 : 0.2126f,
	      kb = old   ? 0.114f
	           : big ? 0.0593f
	                 : 0.0722f,
	      kg = 1 - kr - kb, y = wide ? 1 : 255 / 219.0f, c = wide ? 1 : 255 / 224.0f, black = wide ? 0 : 16 / 255.0f, grey = 128 / 255.0f;
	_colours = (Colours){.from = {black, grey, grey, 0},
	                     .red = {y, 0, 2 * (1 - kr) * c, 0},
	                     .green = {y, -2 * kb * (1 - kb) / kg * c, -2 * kr * (1 - kr) / kg * c, 0},
	                     .blue = {y, 2 * (1 - kb) * c, 0, 0},
	                     .shift = 0.25f / CVPixelBufferGetWidthOfPlane(im, 1)}; // colour sits on the left of its pair of pixels
	LogLine(@"quick picture: %.0fx%.0f, colours %@", z.width, z.height, kind);
}

// ---- What the screen says

- (void)seen:(Waiting *)w at:(double)t {
	if (t <= 0 || !w->number) return;
	if (self.told) self.told((Drawn){.number = w->number, .shown = t});
	double flight = t - w->given;
	dispatch_async(_q, ^{ [self judge:flight]; });
}

// The PS5's 60 pictures a second and the screen's are never quite the same, so in time every picture waits for the one before it, a whole
// turn of the screen. Leaving out a single one ends that. If it does not, the way to the screen is that long here, and then it is hardly
// ever tried again.
- (void)judge:(double)flight {
	_least = MIN(_least, flight);
	if (++_n < LOOK) return;
	double least = _least, now = CACurrentMediaTime();
	_least = 9;
	_n = 0;
	if (_before) {
		_pause = least < _before - 0.005 ? AGAIN_FIRST : MIN(_pause * 2, 600);
		_next = now + _pause;
		_before = 0;
	}
	if (least < QUEUED || now < _next) return;
	_before = least;
	_leave = YES;
}

// ---- Which of the two pictures is seen

- (void)front:(BOOL)yes {
	_turn++;
	self.on = yes;
	CAMetalLayer *l = _to;
	dispatch_async(dispatch_get_main_queue(), ^{
		[CATransaction begin];
		[CATransaction setDisableActions:YES];
		l.hidden = !yes;
		[CATransaction commit];
	});
}

- (void)hide:(double)after {
	dispatch_async(_q, ^{
		os_unfair_lock_lock(&self->_lock);
		[self->_line removeAllObjects];
		os_unfair_lock_unlock(&self->_lock);
		int turn = ++self->_turn;
		self->_drawn = 0;
		dispatch_after(dispatch_time(DISPATCH_TIME_NOW, after * NSEC_PER_SEC), self->_q, ^{
			if (turn == self->_turn && self.on) [self front:NO];
		});
	});
}
@end
