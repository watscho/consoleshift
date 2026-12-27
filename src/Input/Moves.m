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
