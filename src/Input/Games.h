// Ready-made keyboard profiles: the keys of the PC version of a game on the default PS5 buttons of the same actions
typedef struct {
	const char *id, *name; // the id is saved in the settings and never changes
	struct {
		const char *name, *keys;
	} layout[2]; // the second one is optional, T switches between them
	int car;     // 1: the game tells through the triggers when the player drives, see carSign
} Game;

extern const Game GAMES[]; // the first one is the default
extern const int GAME_COUNT;
#define GAME_TOP 12 // so many come first in the lists, then the user's own ones, then the other games by name
