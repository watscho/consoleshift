#import "Games.h"

// How to write keys: an action, then one or two keys, then a comma. Actions are the ids in Keys.m, keys are the names from the same file
// without spaces: LeftClick, ScrollUp, Fn. The usual keys (arrows for the D-pad, Esc, V, B, T) are added by Keys.m where the game leaves
// them free.
#define WASD "lu W, ld S, ll A, lr D, "
#define WALK "walk Z, "
#define AIM "r2 LeftClick, l2 RightClick LeftOption, "                 // Option: aiming with a trackpad
#define WHEEL "r2 W, l2 S, ll A, lr D, lu LeftShift, ld LeftControl, " // Shift and Control lean on a motorcycle
#define PEDALS "r2 W, l2 S, ll A, lr D, "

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

    // From here on by name, see GAME_TOP. Also from published lists for the PC and PS5 versions, none was tried in its game
    {"alanwake2",
     "Alan Wake 2",
     {{"", WASD WALK AIM "l3 LeftShift, x F Return, o E Backspace, sq R, tr LeftControl I, l1 Space, r1 MiddleClick Q, r3 C, dl 1 ←, du 2 "
                         "↑, dr 3 →, dd 4 ↓, touch Tab M"}}},
    {"acmirage",
     "Assassin's Creed Mirage",
     {{"", WASD "walk LeftControl, x Space Return, o C Backspace, sq LeftOption, tr E, l1 Q, r1 LeftClick F, l2 RightClick, r2 G, l3 "
                "LeftShift, r3 R MiddleClick, du B ↑, dr X →, dl V ←, dd H ↓, opt Esc I, create K"}}},
    {"acshadows",
     "Assassin's Creed Shadows",
     {{"", WASD WALK "x Space Return, o LeftOption LeftControl, sq C, tr E, l1 Q, r1 LeftClick F, l2 RightClick, r2 G, l3 LeftShift, r3 V "
                     "MiddleClick, du H ↑, dr R →, dd X ↓, dl Tab ←, opt Esc I"}}},
    {"acvalhalla",
     "Assassin's Creed Valhalla",
     {{"", WASD "walk LeftControl, x Space Return, o C Backspace, sq LeftOption, tr E, l1 Q, r1 LeftClick F, l2 RightClick, r2 R, l3 "
                "LeftShift, r3 V MiddleClick, dl X ←, dr H →, dd G ↓"}}},
    {"atomicheart",
     "Atomic Heart",
     {{"", WASD AIM "x Space Return, o LeftShift Backspace, sq R Tab, tr V, l1 Q, r1 F, r3 LeftControl C, l3 Z, du E ↑, dd X ↓, dl "
                    "ScrollUp ←, dr ScrollDown →, touch I M"}}},
    {"arkhamknight",
     "Batman: Arkham Knight",
     {{"On Foot", WASD "x Space Return, o MiddleClick Q, sq LeftClick, tr RightClick, l2 LeftOption 1, r2 LeftControl, l1 E, r1 F, l3 "
                       "LeftShift, r3 Z, du X ↑, dd G ↓, dl C ←, dr V →, touch Tab M"},
      {"Batmobile", "r2 W, sq S, ll A, lr D, tr LeftClick, x Space LeftShift, o MiddleClick Q, l2 RightClick LeftOption, l1 E, r1 F, r3 R, "
                    "l3 Z, du X ↑, dd G ↓, dl C ←, dr V →, touch Tab M"}}},
    {"wukong",
     "Black Myth: Wukong",
     {{"", WASD "walk LeftOption, x LeftControl Return, o Space Backspace, sq LeftClick, tr RightClick, l1 R, r1 LeftShift, l2 V, r2 E Q, "
                "l3 G, r3 MiddleClick, dl Z ←, du X ↑, dr C →"}}},
    {"borderlands3",
     "Borderlands 3",
     {{"On Foot", WASD AIM
       "l3 LeftShift, x Space Return, o LeftControl Backspace, sq E R, tr Q ScrollDown, l1 F, r1 G, r3 V, du X ↑, dd C ↓, touch Tab M"},
      {"Driving", WASD AIM "l1 LeftShift, r1 Space G, l3 F, r3 V, x Return, o E Backspace, sq R, tr Q, du X ↑, dd C ↓, touch Tab M"}}},
    {"borderlands4",
     "Borderlands 4",
     {{"On Foot", WASD AIM "l3 LeftShift, x Space Return, o LeftControl Backspace, sq E R, tr Q ScrollDown, l1 F, r1 G, r3 V, du Z ↑, dd C "
                           "↓, dl H ←, dr X →, touch Tab M"},
      {"Driving", WASD AIM "l1 LeftShift, r1 Space G, l3 F, r3 V, x Return, o E Backspace, sq R, tr ScrollDown Q, du Z ↑, dd C ↓, dl H ←, "
                           "dr X →, touch Tab M"}}},
    {"expedition33",
     "Clair Obscur: Expedition 33",
     {{"", WASD "x Space Return, o Q Backspace, sq E, tr R, l1 LeftControl, r1 F, l2 RightClick LeftOption, r2 LeftShift LeftClick, l3 T, "
                "r3 C MiddleClick, du M ↑, dd G ↓, opt Tab P, touch Esc V"}}},
    {"control",
     "Control",
     {{"", WASD WALK AIM
       "l3 LeftShift, x Space Return, o LeftControl Backspace, sq F, tr V, l1 Q, r1 E, r3 C MiddleClick, du Tab ↑, dd R ↓, touch M G"}}},
    {"darksouls3",
     "Dark Souls III",
     {{"", WASD "walk LeftOption, o Space Backspace, x E Return, sq R, tr F, l1 RightClick, r1 LeftClick, l2 LeftControl, r2 LeftShift, l3 "
                "X, r3 Q MiddleClick, du ScrollUp ↑, dd ScrollDown ↓, touch G M"}}},
    {"daysgone",
     "Days Gone",
     {{"On Foot", WASD WALK AIM "l3 LeftShift, x Space Return, o LeftControl Backspace, sq E R, tr F ScrollDown, l1 Q, r1 Tab, r3 "
                                "MiddleClick V, du B ↑, dd H ↓, dl X ←, dr G →, touch M I, opt Esc, create P"},
      {"Driving", WHEEL "x LeftOption Return, o Space Backspace, r1 LeftClick, l1 RightClick Q, sq E R, tr F, l3 C, r3 MiddleClick V, du B "
                        "↑, dd H ↓, dl X ←, dr G →, touch M I, opt Esc, create P"}}},
    {"deadisland2",
     "Dead Island 2",
     {{"", WASD "r2 LeftClick, l2 RightClick, l1 LeftOption, r1 Q, l3 LeftShift, r3 E, x Space Return, o LeftControl Backspace, sq F R, tr "
                "ScrollUp MiddleClick, du X ↑, dd H ↓, dl Y ←, touch Tab M"}}},
    {"deadspace",
     "Dead Space",
     {{"", WASD WALK AIM "l3 LeftShift, x E Return, o F Backspace, sq R, tr C X, l1 Q, r1 Space MiddleClick, r3 B, du 1 ↑, dr 2 →, dd 3 ↓, "
                         "dl 4 ←, touch Tab M, create K"}}},
    {"deathstranding",
     "Death Stranding",
     {{"On Foot", WASD "walk LeftControl, " AIM "l3 LeftShift, x Space Return, o C Backspace, sq F V, tr E Z, l1 G, r1 Q, r3 MiddleClick "
                       "X, du 4 ↑, dr 1 →, dl 3 ←, dd 2 ↓, opt Tab Esc, touch 5 M"},
      {"Driving", PEDALS "l3 LeftShift, x Space Return, o LeftControl Backspace, sq F V, tr C, l1 G, r1 Q, r3 MiddleClick X, du 4 ↑, dr 1 "
                         "→, dl 3 ←, dd 2 ↓, opt Tab Esc, touch 5 M"}}},
    {"doometernal",
     "DOOM Eternal",
     {{"", WASD WALK AIM "x Space Return, o LeftShift Backspace, sq C, tr R, l1 LeftControl, r1 Q, l3 X, r3 E MiddleClick, du F ↑, dl G ←, "
                         "dr V →, touch Tab M"}}},
    {"dyinglight2",
     "Dying Light 2",
     {{"", WASD "walk LeftControl, r1 Space, x H Return, o C Backspace, sq F R, tr X, l1 RightClick, l2 MiddleClick LeftOption, r2 "
                "LeftClick, l3 LeftShift, r3 Q, du 2 ↑, dd T ↓, dl 1 ←, dr 3 →, touch I M"}}},
    {"f125", "F1 25", {{"", PEDALS "x Space Return, o M Backspace, sq LeftShift, tr F, l1 T, r1 C, l3 Q, r3 R, touch X"}}},
    {"fallout4",
     "Fallout 4",
     {{"", WASD "walk X, r2 LeftClick, l2 RightClick, l3 LeftShift, r3 LeftControl, x E Return, o Tab Backspace, sq R, tr Space, l1 Q, r1 "
                "LeftOption, du F ↑, dl 1 ←, dr 2 →, dd 3 ↓, touch V MiddleClick"}}},
    {"farcry6",
     "Far Cry 6",
     {{"On Foot", WASD AIM "l3 LeftShift, x Space Return, o LeftControl C, sq R E, tr Z ScrollDown, l1 Q, r1 MiddleClick, r3 F, du X ↑, dd "
                           "B ↓, dr G →, touch Tab M, opt Esc U, create K"},
      {"Driving", PEDALS "l3 LeftShift, o Space Backspace, x X V, sq E R, tr Z ScrollDown, l1 LeftClick RightClick, r1 MiddleClick, r3 4, "
                         "dd LeftControl ↓, touch Tab M, opt Esc U, create K"}}},
    {"forza5",
     "Forza Horizon 5",
     {{"",
       PEDALS "lu I, ld K, x Space Return, o E Backspace, sq Q, tr R, l1 LeftShift, r1 Tab, l3 G, r3 H, du P ↑, dd C ↓, dl V ←, touch M"}}},
    {"tsushima",
     "Ghost of Tsushima",
     {{"", WASD "sq LeftClick, tr RightClick, l1 Q, r1 F, l2 LeftControl, r2 E T, l3 LeftShift, r3 C, x Space Return, o LeftOption "
                "Backspace, du X ↑, dd Z ↓, dl H ←, dr P →, touch MiddleClick V, opt Esc Tab"}}},
    {"gow",
     "God of War",
     {{"", WASD WALK "r1 LeftClick, r2 RightClick, l2 LeftControl LeftOption, l1 Q, l3 LeftShift, r3 MiddleClick C, x Space Return, o E "
                     "Backspace, sq F, tr R, du T ↑, dd X ↓, dl 2 ←, dr 1 →, touch M I"}}},
    {"ragnarok",
     "God of War Ragnarök",
     {{"", WASD WALK "r1 LeftClick, r2 RightClick, l2 LeftControl LeftOption, l1 Q, l3 LeftShift, r3 MiddleClick C, x Space Return, o E "
                     "Backspace, sq F, tr R, du T ↑, dd 3 ↓, dl 2 ←, dr 1 →, touch M I"}}},
    {"helldivers2",
     "Helldivers 2",
     {{"On Foot", WASD "walk X, " AIM "l3 LeftShift, x Space E, o C Z, sq R, tr 1 2, l1 LeftControl, r1 Q, r3 F MiddleClick, du V ↑, dr G "
                       "→, dd 5 ↓, dl B ←, create K, touch Tab M"},
      {"Driving", "r2 W LeftClick, l2 S RightClick, ll A, lr D, r1 LeftShift, l1 LeftControl, sq Space, l3 F, x E Return, o C Backspace, "
                  "tr 1 2, r3 MiddleClick, du V ↑, dr G →, dd 5 ↓, dl B ←, create K, touch Tab M"}}},
    {"horizonfw",
     "Horizon Forbidden West",
     {{"", WASD "r2 LeftClick G, l2 RightClick LeftOption, l3 LeftShift, x Space Return, o LeftControl Backspace, sq C, tr E, l1 Tab F, r1 "
                "MiddleClick T, r3 V, du Q ↑, dd R ↓, dl Z ←, dr X →, touch M I"}}},
    {"horizonzd",
     "Horizon Zero Dawn",
     {{"", WASD AIM "l3 LeftShift, x Space Return, o LeftControl Backspace, sq C, tr E, l1 Tab, r1 R MiddleClick, r3 V, du Q ↑, dd F ↓, dl "
                    "Z ←, dr X →, touch M I"}}},
    {"indianajones",
     "Indiana Jones and the Great Circle",
     {{"", WASD WALK AIM "l3 LeftShift, x Space Return, o LeftControl Backspace, sq E, tr Q, l1 V, r1 F, r3 R MiddleClick, du 2 ↑, dl 1 ←, "
                         "dr Tab →, dd 3 ↓, touch J M"}}},
    {"ittakestwo",
     "It Takes Two",
     {{"", WASD WALK AIM "x Space Return, o LeftControl Q, sq LeftShift, tr E, l1 Tab, r1 F, l3 V, r3 MiddleClick C, touch M"}}},
    {"kcd2",
     "Kingdom Come: Deliverance II",
     {{"", WASD "walk LeftControl, x E Return, o Space Backspace, sq F, tr X, l1 Q, r1 MiddleClick, l2 RightClick LeftOption, r2 "
                "LeftClick, l3 LeftShift, r3 C Tab, du M ↑, dd I ↓, dl 1 ←, dr 5 →, touch T V"}}},
    {"liesofp",
     "Lies of P",
     {{"", WASD WALK "o Space Backspace, x E Return, sq R, tr F, l1 LeftShift, r1 LeftClick, l2 LeftControl, r2 RightClick, l3 Q, r3 "
                     "MiddleClick, du T ↑, dd G ↓, dl X ←, dr Tab →, touch C M"}}},
    {"mafia",
     "Mafia: Definitive Edition",
     {{"On Foot", WASD WALK "r2 LeftClick, l2 RightClick, l3 LeftShift, x LeftControl Return, o Q Backspace, sq E R, tr Space LeftOption, "
                            "l1 MiddleClick 1, r1 G, r3 X F, du H ↑, dd Y ↓, opt Tab Esc"},
      {"Driving", PEDALS "o Space Backspace, x F Return, sq E LeftControl, tr LeftOption, l1 LeftClick RightClick, r1 G, l3 H, r3 "
                         "LeftShift, dl 5 ←, dr 3 →, touch L M, opt Tab Esc"}}},
    {"spiderman",
     "Marvel's Spider-Man, Miles Morales",
     {{"", WASD WALK "r2 LeftShift, x Space Return, sq LeftClick, o LeftControl Backspace, tr F, l2 RightClick LeftOption, l1 Q "
                     "MiddleClick, r1 E, l3 X, r3 V, dd 1 ↓, du R ↑, dl P ←, dr G →, touch Tab M"}}},
    {"metroexodus",
     "Metro Exodus",
     {{"", WASD AIM "l3 LeftShift, x Space Return, o LeftControl C, sq E R, tr 1 2, l1 Z I, r1 X Tab, r3 V MiddleClick, du Q ↑, dd T G, dl "
                    "F ←, dr H →, touch M"}}},
    {"mhwilds",
     "Monster Hunter Wilds",
     {{"Melee", WASD "x Space Return, o RightClick F, tr LeftClick, sq E, l1 LeftControl, l2 LeftOption, r1 LeftShift, r2 R MiddleClick, "
                     "l3 G, r3 B, du Tab ↑, dd Q ↓, dr X →, create K, touch M V"},
      {"Bow and Bowgun", WASD "x Space Return, o F Backspace, tr R, sq E, l1 LeftControl, l2 RightClick LeftOption, r1 LeftShift, r2 "
                              "LeftClick MiddleClick, l3 G, r3 B, du Tab ↑, dd Q ↓, dr X →, create K, touch M V"}}},
    {"nfsunbound",
     "Need for Speed Unbound",
     {{"", PEDALS "lu I, ld K, x LeftShift Return, o E Backspace, sq Space, tr C, l1 L, r1 O, l3 X, r3 H"}}},
    {"nomanssky",
     "No Man's Sky",
     {{"On Foot", WASD "r2 LeftClick, l1 RightClick, l2 F LeftOption, r1 Q, r3 LeftShift, l3 C, x Space Return, o MiddleClick Backspace, "
                       "sq E R, tr G, du Z ↑, dd X ↓, dl H ←, dr 3 →, touch Tab"},
      {"Ship", "r2 W, l2 S, l1 A, r1 D Space, lu ↑, ld ↓, ll ←, lr →, x LeftClick Return, o LeftShift Backspace, sq E, tr G, l3 C, r3 "
               "RightClick, du 2 MiddleClick, dd M X, dl 1, dr 3, touch Tab"}}},
    {"ratchet",
     "Ratchet & Clank: Rift Apart",
     {{"", WASD WALK AIM "l3 C, x Space Return, o LeftControl Backspace, sq F, tr E MiddleClick, l1 Q, r1 LeftShift, r3 V, du 1 ↑, dr 2 →, "
                         "dd 3 ↓, dl 4 ←, touch Tab M"}}},
    {"re4",
     "Resident Evil 4",
     {{"", WASD WALK AIM
       "r1 LeftShift Q, l3 X, x F Return, o E Backspace, sq R, tr Tab I, l1 Space, r3 LeftControl C, du 1 ↑, dl 2 ←, dd 3 ↓, dr 4 →"}}},
    {"revillage",
     "Resident Evil Village",
     {{"", WASD WALK AIM "l3 LeftShift, x F Return, o Q Backspace, sq R, tr Tab I, l1 Space, r1 LeftControl, r3 C MiddleClick, dl 1 ←, du "
                         "2 ↑, dr 3 →, dd 4 ↓"}}},
    {"returnal",
     "Returnal",
     {{"", WASD AIM "l3 LeftControl, x Space Return, o LeftShift Backspace, sq F MiddleClick, tr E, l1 Q 1, r1 R, r3 T, du G ↑, dd Z ↓, dl "
                    "2 ←, dr 3 →, touch Tab M"}}},
    {"rocketleague",
     "Rocket League",
     {{"", PEDALS "lu E, ld Q, x RightClick Return, o LeftClick Backspace, sq LeftShift, tr Space, l1 Tab, r1 F, l3 X, r3 MiddleClick C, "
                  "du 1 ↑, dl 2 ←, dr 3 →, dd 4 ↓, touch T"}}},
    {"stalker2",
     "S.T.A.L.K.E.R. 2",
     {{"", WASD "walk X, " AIM "l3 LeftShift, x Space Return, o LeftControl Backspace, sq F R, tr ScrollDown H, l1 Tab Z, r1 L C, r3 V, du "
                "T ↑, dd I ↓, dl Q ←, dr E →, touch M P"}}},
    {"sekiro",
     "Sekiro",
     {{"", WASD "walk LeftOption, x Space Return, o LeftShift Backspace, sq E, tr Z, l1 RightClick, r1 LeftClick, l2 F, r2 LeftControl, l3 "
                "Q, r3 MiddleClick, du R ↑, dd V ↓, dl C ←, dr X →"}}},
    {"skyrim",
     "Skyrim",
     {{"", WASD "walk LeftShift, r2 LeftClick, l2 RightClick, l1 LeftOption, r1 Z, l3 LeftControl, r3 F, x E Return, o Tab Backspace, sq "
                "R, tr Space, du Q ↑, dl 1 ←, dr 2 →, touch T, opt J Esc"}}},
    {"splitfiction",
     "Split Fiction",
     {{"", WASD WALK AIM "x Space Return, o LeftControl Q, sq LeftShift, tr E, l1 Tab, r1 F, l3 V, r3 G, du MiddleClick ↑, touch M"}}},
    {"jedisurvivor",
     "Star Wars Jedi: Survivor",
     {{"", WASD "x Space Return, o Tab Backspace, sq LeftClick, tr F, l1 RightClick, r1 LeftControl, l2 3, r2 2, l3 LeftShift, r3 E "
                "MiddleClick, du Q ↑, dd R ↓, dl X ←, dr C →, touch M V"}}},
    {"outlaws",
     "Star Wars Outlaws",
     {{"On Foot", WASD "walk H, " AIM "l3 LeftShift, x Space Return, o LeftControl C, sq V, tr 1 ScrollUp, l1 Q, r1 F R, r3 E, du B ↑, dd "
                       "G ↓, dl U ←, dr Y →, touch M Tab, create K"},
      {"Speeder", "r2 W, l2 S LeftControl, ll A, lr D, sq LeftShift, x Space Return, o R Backspace, tr C, l1 Q LeftClick, r1 E, l3 X, r3 "
                  "MiddleClick, du B ↑, dd G ↓, dl U ←, dr Y →, touch M Tab, create K"}}},
    {"stellarblade",
     "Stellar Blade",
     {{"", WASD "walk C, sq LeftClick, tr RightClick, x Space Return, o LeftShift Backspace, l1 E, r1 LeftOption, l2 LeftControl, r2 F, l3 "
                "V, r3 MiddleClick T, du Q ↑, dd R ↓, dr M →, touch Tab"}}},
    {"terraria",
     "Terraria",
     {{"", WASD "r2 LeftClick, l2 Space, x R Return, o E RightClick, sq F, tr Esc I, l1 ScrollUp 1, r1 ScrollDown 2, l3 LeftShift, r3 "
                "LeftControl"}}},
    {"motorfest",
     "The Crew Motorfest",
     {{"",
       PEDALS "lu I, ld K, x LeftShift Return, o Backspace X, sq Space, tr R, l1 Q, r1 E, l3 H, r3 F, dd C ↓, dl P ←, dr V →, touch M"}}},
    {"tlou1",
     "The Last of Us Part I",
     {{"", WASD "walk LeftControl, r2 LeftClick R, l2 RightClick LeftOption, l1 LeftShift, r1 Q, x Space Return, o C Backspace, sq F, tr "
                "E, l3 X, r3 T, du ↑ ScrollUp, dd ↓ ScrollDown, dl 2 ←, dr 3 →, touch Tab"}}},
    {"tlou2",
     "The Last of Us Part II",
     {{"", WASD "walk LeftControl, r2 LeftClick R, l2 RightClick, l1 LeftShift LeftOption, r1 Q, x Space Return, o C Backspace, sq F, tr E "
                "Y, l3 X, r3 T, du ↑ ScrollUp, dd ↓ ScrollDown, dl 2 ←, dr 3 →, touch Tab"}}},
    {"uncharted",
     "Uncharted: Legacy of Thieves",
     {{"On Foot", WASD "walk LeftControl, r2 LeftClick, l2 RightClick LeftOption, l1 Q, r1 G, x Space Return, o LeftShift Backspace, sq F, "
                       "tr E R, l3 C, r3 MiddleClick Z, dd V ↓, dl 1 ←, dr 2 →, touch J M"},
      {"Driving", PEDALS "sq LeftShift F, touch RightClick J, tr E, l1 Q, r1 G, x Space Return, o LeftControl Backspace, l3 C, r3 "
                         "MiddleClick Z, dd V ↓, dl 1 ←, dr 2 →"}}},
};
const int GAME_COUNT = sizeof GAMES / sizeof *GAMES;
