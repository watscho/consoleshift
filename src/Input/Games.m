#import "Games.h"

// How to write keys: an action, then one or two keys, then a comma. Actions are the ids in Keys.m, keys are the names from the same file
// without spaces: LeftClick, ScrollUp, Fn. The usual keys (arrows for the D-pad, Esc, V, B, T) are added by Keys.m where the game leaves
// them free.
#define WASD "lu W, ld S, ll A, lr D, "
#define WALK "walk Z, "
#define AIM "r2 LeftClick, l2 RightClick LeftOption, "                 // Option: aiming with a trackpad
#define WHEEL "r2 W, l2 S, ll A, lr D, lu LeftShift, ld LeftControl, " // Shift and Control lean on a motorcycle

const Game GAMES[] = {
    {"gta6",
     "GTA VI",
     {{"On Foot",
       WASD WALK AIM "l3 LeftShift, x Space Return, o LeftControl Backspace, sq R, tr F E, l1 Tab, r1 Q, r3 C, du ↑ MiddleClick"},
      {"Driving", WHEEL "x Space Return, r1 LeftClick RightClick, o H X, sq R, tr F, l1 Tab, l3 E, r3 C, dl Q ←, du ↑ MiddleClick"}},
     1},
    {"gta5",
     "GTA V",
     {{"On Foot", WASD WALK AIM "x LeftShift Return, sq Space, o R Backspace, tr F, l1 Tab, r1 Q, l3 LeftControl X, r3 C, dr E →, "
                                "du ↑ MiddleClick"},
      {"Driving", WHEEL "r1 Space, l1 LeftClick RightClick, x X Return, sq Tab, o R Backspace, tr F, l3 E, r3 C, dl Q ←, dr H →, "
                        "du ↑ MiddleClick"}}},
    // Holding Q also slows the horse down, Ctrl calms it. Dead Eye is the middle button while aiming.
    {"rdr2",
     "Red Dead Redemption 2",
     {{"", WASD WALK AIM "x LeftShift Return, sq Space, l3 LeftControl, tr E, o R F, r1 Q, l1 Tab, r3 MiddleClick C, dr B →, dl J ←, "
                         "du H ↑, touch V, opt Esc M, create P"}}},
    {"cyberpunk",
     "Cyberpunk 2077",
     {{"On Foot", WASD WALK "r2 LeftClick, l2 RightClick, l3 LeftShift, x Space Return, o LeftControl C, sq F R, r3 Q, tr LeftOption 1, "
                            "r1 MiddleClick E, l1 Tab, du X ↑, dr V →, touch M I"},
      {"Driving", "r2 W, l2 S, ll A, lr D, x Space Return, l3 LeftControl, sq V, r1 LeftClick R, tr LeftOption 1, dr Q →, o F, "
                  "r3 MiddleClick C, l1 Tab, du X ↑, touch M I"}}},
    // The PC version has the strong attack on Shift + click. Here it is one key, V
    {"witcher3",
     "The Witcher 3",
     {{"", WASD "walk LeftControl, x LeftShift E, o Space LeftOption, sq LeftClick, tr V, l2 RightClick, r2 Q, l1 Tab, r1 MiddleClick C, "
                "r3 Z, l3 X, dl 1 ←, dr 2 →, du R ↑, dd F ↓, touch M I"}}},
    // The PC version has the strong attack on Shift + click and the skill on Shift + right click. Here they are Shift and Ctrl alone
    {"eldenring",
     "Elden Ring",
     {{"", WASD "walk LeftOption, o Space Backspace, x F Return, l3 X, r1 LeftClick, r2 LeftShift, l1 RightClick, l2 LeftControl, sq R, "
                "tr E, r3 Q MiddleClick, touch G V"}}},
    {"spiderman2",
     "Marvel's Spider-Man 2",
     {{"", WASD WALK "r2 LeftShift, x Space Return, sq LeftClick, o LeftControl Backspace, l1 T 3, r1 E MiddleClick, tr F, "
                     "l2 RightClick LeftOption, dd 1 ↓, l3 X, r3 V C, touch Tab M"}}},
    // Spells: hold the left mouse button (R2) and press 1 to 4
    {"hogwarts",
     "Hogwarts Legacy",
     {{"", WASD AIM "l3 LeftShift, x Space 4, o LeftControl 3, sq F 2, tr Q 1, dl R ←, dd G ↓, l1 Tab, r1 Z X, r3 MiddleClick C, dr T →, "
                    "touch M V"}}},
    // The wheel goes along the hotbar as in the PC version, away from the player is to the left. So do 1 and 2
    {"minecraft",
     "Minecraft",
     {{"", WASD AIM
       "x Space Return, o LeftShift Backspace, l3 LeftControl, tr E, sq F, dd Q ↓, l1 1 ScrollUp, r1 2 ScrollDown, du C ↑, dr T →, "
       "r3 MiddleClick"}}},
    // As in EA SPORTS FC 26 on a keyboard alone: arrows run, W A S D are the four buttons, I J K L the right stick for skill moves
    {"easportsfc",
     "EA SPORTS FC",
     {{"", "lu ↑, ld ↓, ll ←, lr →, x A Return, sq S, o D Backspace, tr W, r2 E LeftShift, l1 Q, l2 C, r1 Z, ru I, rd K, rl J, rr L, "
           "du 1, dd 2, dl 3, dr 4, l3 X, r3 F"}}},
    // The keyboard of an emulator: arrows for the D-pad, W A S D for the four buttons
    {"classic",
     "Classic",
     {{"",
       "tr W, sq A, x S, o D, l1 Q, r1 E, l2 Z RightClick, r2 C LeftClick, create RightShift B, opt Return Esc, lu I, ld K, ll J, lr L, "
       "l3 X, r3 F MiddleClick"}}},
    {"nomouse",
     "No Mouse",
     {{"", WASD WALK "ru ↑, rd ↓, rl ←, rr →, du 1, dd 2, dl 3, dr 4, x K Return, sq J Space, o L Backspace, tr I, l1 Q U, r1 E O, "
                     "l2 LeftShift RightClick, r2 RightShift LeftClick, l3 X, r3 C"}}},
};
const int GAME_COUNT = sizeof GAMES / sizeof *GAMES;
