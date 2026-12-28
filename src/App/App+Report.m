// Connection report: one line a second while watching, kept in memory and written to a file only when the user saves it
#import "AppInternal.h"
#import <UniformTypeIdentifiers/UniformTypeIdentifiers.h>

#define LINES 3600 // an hour

// Only numbers, and one of the three words of `phase` and of `side`: no names, addresses or dates can get into the file. Every line is
// about the second before it. When a column changes its meaning, raise the number in schema_version; new columns go to the end.
static NSString *const kColumns =
    @"schema_version,run,elapsed_ms,phase,height,hdr,fps_target,sharp,delay_ms,real_delay_ms,spare_p95_ms,rx_fps,"
    @"rx_mbps,gap_p95_ms,gap_max_ms,jitter_p95_ms,lost,late,packet_loss_pct,queue_p95_ms,round_trip_ms,"
    @"needed_ms,auto,router_ms,router_max_ms,router_lost,side,ultra,decode_p95_ms,draw_p95_ms";

@implementation App (Report)

- (void)keepLines:(BOOL)on {
	[_lineTimer invalidate];
	_lineTimer = nil;
	if (!on) return;
	__weak App *me = self;
	_lineTimer = [NSTimer timerWithTimeInterval:1 repeats:YES block:^(NSTimer *t) { [me keepLine]; }];
	[NSRunLoop.mainRunLoop addTimer:_lineTimer forMode:NSRunLoopCommonModes];
}

- (void)keepLine {
	if (self.player.lastVideo <= 0) return;
	__weak App *me = self;
	[self.player totals:^(Totals t) {
		App *a = me;
		if (!a || !t.began) return;
		if (t.began != a->_lineWas.began) { // a new session counts from zero
			a->_lineWas = (Totals){.began = t.began, .at = t.began};
			a->_run++;
		}
		[a.player timing:t.at - a->_lineWas.at then:^(Timing w) { [me addLine:t timing:w]; }];
	}];
}

static NSString *num(double v, int digits) { return isnan(v) ? @"" : [NSString stringWithFormat:@"%.*f", digits, v]; }

- (void)addLine:(Totals)t timing:(Timing)w {
	Totals was = _lineWas;
	double sec = t.at - was.at, age = t.at - t.began;
	if (t.began != was.began || sec < 0.1) return;
	_lineWas = t;
	BOOL stopped = w.idle > 0.5;
	Side side = troubleIn(w);
	NSArray<NSString *> *x = @[
		@"1",
		num(_run, 0),
		num(age * 1000, 0),
		stopped   ? @"paused"
		: age < 5 ? @"start"
		          : @"steady",
		num(_tall, 0),
		num(_isHDR, 0),
		num(qGet(@"fps"), 0),
		num(self.player.sharp, 0),
		num(self.player.delay * 1000, 0),
		num(w.shown * 1000, 1),
		num(w.left95 * 1000, 1),
		num((t.frames - was.frames) / sec, 1),
		num((t.bytes - was.bytes) * 8 / 1e6 / sec, 2),
		num(w.gap95 * 1000, 1),
		num((stopped ? w.idle : w.gapMax) * 1000, 1),
		num(w.slip95 * 1000, 1),
		num(t.lost - was.lost, 0),
		num(t.late - was.late, 0),
		num(w.loss * 100, 2),
		num(w.wait95 * 1000, 2),
		num(_rtt > 0 ? _rtt * 1000 : NAN, 1),
		num(w.need * 1000, 1),
		num([self autoOn], 0),
		num(w.way * 1000, 1),
		num(w.wayMax * 1000, 1),
		isnan(w.way) ? @"" : num(w.wayLost, 0),
		@[ @"", @"ps5", @"mac", @"both" ][side],
		num([self ultraOn], 0),
		num(w.decode95 * 1000, 2),
		num(w.draw95 * 1000, 2)
	];
	if (!_lines) _lines = [NSMutableArray new];
	[_lines addObject:[x componentsJoinedByString:@","]];
	if (_lines.count > LINES) [_lines removeObjectAtIndex:0];
}

- (void)saveReport:(id)x {
	if (!_lines.count) return;
	[self freeMouse];
	NSSavePanel *s = [NSSavePanel savePanel];
	s.allowedContentTypes = @[ UTTypeCommaSeparatedText ];
	s.nameFieldStringValue = @"ConsoleShift connection";
	s.message = @"One line for every second of the last hour of watching. It holds only numbers: no names, accounts or addresses.";
	void (^done)(NSModalResponse) = ^(NSModalResponse r) {
		if (r != NSModalResponseOK) return;
		dispatch_async(dispatch_get_main_queue(), ^{ [self reportTo:s.URL]; }); // after the save window has gone
	};
	NSWindow *w = self.mini ?: self.win;
	w.visible ? [s beginSheetModalForWindow:w completionHandler:done] : [s beginWithCompletionHandler:done];
}

- (void)reportTo:(NSURL *)u {
	NSError *e = nil;
	NSString *s = [NSString stringWithFormat:@"%@\n%@\n", kColumns, [_lines componentsJoinedByString:@"\n"]];
	if ([s writeToURL:u atomically:YES encoding:NSUTF8StringEncoding error:&e]) {
		LogLine(@"connection report saved, %lu lines", _lines.count);
		if ([self canCapture]) [self toast:@"Connection report saved"];
		return;
	}
	NSAlert *a = [NSAlert new];
	a.messageText = @"Couldn't save the report";
	a.informativeText = e.localizedDescription ?: @"";
	[a beginSheetModalForWindow:self.mini ?: self.win completionHandler:nil];
}

@end
