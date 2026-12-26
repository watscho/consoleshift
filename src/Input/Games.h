// Ready-made keyboard profiles: the keys of the PC version of a game on the default PS5 buttons of the same actions
typedef struct {
	const char *id, *name; // the id is saved in the settings and never changes
	struct {
		const char *name, *keys;
	} layout[2]; // the second one is optional, T switches between them
} Game;

extern const Game GAMES[]; // the first one is the default
extern const int GAME_COUNT;
