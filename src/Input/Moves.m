#import "Moves.h"
#import <Foundation/Foundation.h>

static void forget(Moves *m, int k) {
	m->n -= k;
	memmove(m->x, m->x + k, m->n * sizeof *m->x);
	memmove(m->y, m->y + k, m->n * sizeof *m->y);
	memmove(m->t, m->t + k, m->n * sizeof *m->t);
}

void addMove(Moves *m, double now, double x, double y) {
	if (m->n && now - m->t[m->n - 1] < 0.0005) { // a mouse with 8000 reports a second would fill the memory in 8 ms
		m->x[m->n - 1] += x;
		m->y[m->n - 1] += y;
		return;
	}
	if (m->n == 64) forget(m, 1);
	m->x[m->n] = x;
	m->y[m->n] = y;
	m->t[m->n++] = now;
}

// Half of the window lets the stick settle about 10 ms and stop about 15 ms sooner, see the `mouse` test. But a slow movement, or a mouse
// with 125 reports a second, has only one to three reports in it, and the stick would shake twice as much or drop to the centre in between.
// So those keep the whole window.
#define MANY 9 // reports in the whole window that begin the quicker way
#define FEW 4  // with less it ends
void speedOf(Moves *m, double now, double window, bool quick, double *x, double *y) {
	int k = 0;
	while (k < m->n && now - m->t[k] > window) k++;
	if (k) forget(m, k);
	k = 0;
	m->brisk = quick && m->n >= (m->brisk ? FEW : MANY);
	if (m->brisk) {
		window /= 2;
		while (k < m->n && now - m->t[k] > window) k++;
		if (k == m->n) m->n = m->brisk = 0; // stopped: what is older must not move the stick again
	}
	*x = *y = 0;
	for (int i = k; i < m->n; i++) {
		*x += m->x[i];
		*y += m->y[i];
	}
	*x /= window;
	*y /= window;
}

int stepTo(double x, double y) {
	if (!x && !y) return -1;
	return fabs(y) >= fabs(x) ? (y > 0 ? STEP_UP : STEP_DOWN) : x > 0 ? STEP_LEFT : STEP_RIGHT;
}

// Measured on a built-in trackpad: one swipe is 96 to 239 points long and lasts 45 to 150 ms. It has to be one step, like a notch of a
// wheel. Whoever keeps sliding gets more of them, five a second at most.
#define SOON 30.0  // points to the first step; two fingers that only click move less
#define LATER 80.0 // points to each of the next ones
#define REST 0.2   // time from one to the next, s
int slide(Slide *s, double now, bool begins, double x, double y) {
	if (begins || now - s->last > REST) *s = (Slide){0}; // programs that make a wheel smooth do not tell when it begins
	s->last = now;
	s->x += x;
	s->y += y;
	if (fmax(fabs(s->x), fabs(s->y)) < (s->step ? LATER : SOON) || (s->step && now - s->step < REST)) return -1;
	int d = stepTo(s->x, s->y);
	s->x = s->y = 0;
	s->step = now;
	return d;
}
