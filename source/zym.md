# Zym II

Zym II is an interpreter for playing interactive fiction games (text adventures) in Z-code format on SymbOS. It supports Z-machine versions 3, 4, 5, and 8, so it can run most of the games published by Infocom, as well as thousands of other Z-code games created by the interactive fiction community.

More than just an update, Zym II aims to be one of the best Z-code interpreters available on any 8-bit platform, with an optimized assembly core, proportional fonts, colors, scrollback, UNDO, transcripting, no limits on game size or dynamic memory, significant accelerations for Inform 6 games, and optional disk caching for systems with limited RAM.

## Basics

### What can Zym play?

Zym supports Z-Machine versions 3, 4, 5, and 8, so it can play most of the classic Infocom games (like Zork) and most independent Z-code games released since 1993. It does not support Infocom's graphical version 6 format (used in Zork Zero, Shogun, Arthur, and Journey), timed input (used in Border Zone), the character font (optionally used in Beyond Zork), auxilliary files, sound, or command playback.

Zym supports the full size limits of the Z-Machine: 512 KB of code/text and 64 KB of dynamic memory. (This is unusual for an 8-bit interpreter, most of which have smaller limits.) However, games with >48 KB of dynamic memory will suffer a performance hit.

Performance depends on when and how the game was written. Zym II is one of the faster 8-bit interpreters available, but most modern games were never intended to run at 4 MHz. A game's development system is a good guide:

- Infocom/PunyInform: fast.
- Inform 5: moderately fast.
- Inform 6: moderate to annoyingly slow.
- Dialog: annoyingly slow.
- Inform 7: unplayably slow except on high-speed hardware (e.g., SymbOSVM). Even then, running out of stack space is likely.

Many Inform 6 games can be patched to run faster; see "I6 acceleration."

Unicode support is limited. Standard Z-code diacritics will gracefully degrade to ASCII; Unicode-only characters will appear as ?.

### Options

Several settings are adjustable through the Options menu.

**Foreground:** The default foreground color for text.

**Background:** The default background color for text.

**Score notification:** Whether Z-code version 3 games (.Z3) should automatically notify the player of changes in the score. (In version 4 and up, this is controlled by the game; in version 3, it is controlled by the interpreter.)

**UNDO support:** In games that support it, allow the player to type UNDO to take back one turn. (This adds a slight delay every turn while Zym saves the game state. .Z3 games generally do not support UNDO.)

**Disk caching:** Sets the threshold for which parts of the game Zym should keep on disk rather than loading to RAM. Disk caching is slower, but allows loading larger games than would otherwise be able to fit into memory. The default setting, Auto, only uses disk caching when needed.

**Tandy bit:** Sets the infamous "Tandy bit", which slightly alters the behavior of some Infocom games (mainly, censoring some responses in The Witness).

**Pirated:** If asked, tell the game that copy-protection has failed and the game is pirated. (In practice, no major games actually ask, but you never know...)

**Report interpreter as:** What platform to report to the game. Generally this makes little difference, but it slightly alters the output formatting of some Infocom games. More significantly, setting this to Apple IIe keeps Beyond Zork from trying to use the character font (which Zym does not support).

## Player's Guide

### Included games

Most first-time users immediately want to play Zork. (Why not? Go for it!) But Zork was just the beginning: in the decades since, a passionate community of hobbyists and writers have continued to develop interactive fiction into a genuine literary art form.

As an introduction to the world of modern interactive fiction, Zym II is packaged with a small selection of standout games from the last few decades. All are highly regarded within the community, freely distributable, and play well in Zym (even on original hardware).

**PUZZLERS**

These games focus on solving puzzles.

- Lost Pig (Admiral Jota, 2007)
   Grunk (an orc) searches for a lost pig. A short, funny, highly responsive puzzle game often recommended for beginners.

- Suveh Nux (David Fisher, 2007)
   A short puzzle game built around an elegant magic system.
	
- Spider and Web (Andrew Plotkin, 1998)
   Play as a spy retracing their steps for an interrogator. The final puzzle is often cited as one of the best of all time (don't spoil it!)
	
- Anchorhead (Michael Gentry, 1998)
   The definitive Lovecraftian horror adventure, dripping with atmosphere. Requires 1 MB RAM or disk caching.

- Curses (Graham Nelson, 1993)
   A search for a lost map quickly gets out of hand. A sprawling puzzlefest that helped revitalize interest in text games in the 1990s.
	
- The Mulldoon Legacy (Jon Ingold, 1999)
   Explore a magical museum in one of the largest puzzle games ever written. Mostly fair, but takes weeks to solve. Requires 1 MB RAM or disk caching.

- Ad Verbum (Nick Montfort, 2000)
   Unique wordplay-based puzzles.
   
- Tristam Island (Hugo Labrande, 2020)
   Explore a mysterious island after a plane crash. A standout from the modern retro scene (retro-optimized and in the Infocom style, but more fair).

**LITERARY WORKS**

These games are literary experiences with fewer puzzles.

- Photopia (Adam Cadre, 1998)
   Interwoven scenes coalesce into an emotional story about a young girl. An extremely influential work that almost singlehandedly launched literary interactive fiction as a genre.

- Galatea (Emily Short, 2000)
   A conversation with an animate statue. Often cited as a classic example of a complex, emotionally intelligent NPC.
	
- You Are Standing (Aaron Reed, 2023)
   A story about legacy, love, and illness, told through six different styles of text games from across the medium's history.

**EARLY CLASSICS**

The games that started it all.

- Adventure (Crowther & Woods, 1976)
   The grandfather of all adventure games. (This port uses a more modern parser.)
   
- Zork I, II, and III (Infocom, 1980-82)
   Still the definitive "cave-crawl" adventure (if a bit confusing and unfair by modern standards). Open-sourced by Microsoft in 2025.

### How to play

(Loosely adapted from Andrew Plotkin's reference card for new players:
pr-if.org/doc/play-if-card.)

When you see a > prompt, type a command and press Enter. Commands are usually simple imperative sentences beginning with a verb.

Does the game intro suggest ABOUT, INFO, HELP? Try them first!

**BASIC COMMANDS**

"You are standing in an open <field> west of a white <house>, with a boarded front <door>. There is a small <mailbox> here."

You can try all sorts of commands on the <things> you see. Try the commands that make sense! Doors are for opening; buttons are for pushing; pie is for eating. (Try opening the <mailbox>!)

These commands are very common:

LOOK (see what's nearby)
INVENTORY (see what you're carrying - abbreviated "I")
EXAMINE it (abbreviated "X")
TAKE it
DROP it
OPEN it
PUT it IN/ON something
ENTER it
WAIT (abbreviated "Z")

When in doubt, examine more. Many games expect you to EXAMINE every major object.

You might also try:

EAT it / DRINK it / FILL it / SMELL it / LISTEN TO it / BREAK it / BURN it / LOOK UNDER it / UNLOCK it WITH something / CLIMB it / WAVE it / WEAR it / TAKE it OFF / TURN it ON / DIG IN it / PUSH it / PULL it / TURN it / FEEL it / SEARCH it / LISTEN / SLEEP / WAKE UP / JUMP / PRAY / CURSE / SING

Every game understands slightly different commands, but they all look pretty much like these.

**MOVEMENT**

Movement is usually by compass direction, like GO EAST. Normally you'll use one- or two-letter abbreviations: N / S / E / W / NE / SE / NW / SW. (Also, UP / DOWN / IN / OUT.)

**CHARACTERS**

If you meet a person, these might work:

TALK TO name
ASK name ABOUT something
TELL name ABOUT something
GIVE something TO name
SHOW something TO name

**META-COMMANDS**

Some useful meta-commands:

SAVE (save the game)
RESTORE (restore a saved game)
RESTART (start over)
UNDO (take back a move, if enabled!)

**GETTING STUCK?**

If the game doesn't understand, try simpler and more concrete commands. GO EAST - good. FIND A WAY ACROSS THE RIVER - too abstract. (Many games can actually understand fairly complicated commands like TAKE ALL BUT THE BLUE BUTTON FROM THE CABINET, THEN THROW THE APPLE AT THE MANNEQUIN; but shorter commands are more reliable.)

When in doubt, EXAMINE things and try to find new areas to explore.

In older games especially, it IS sometimes possible to lock yourself out of victory without realizing it. Keeping multiple save files can help. (Newer games tend to be less cruel.)

You can find walkthroughs for most classic games online; there's no shame in using them.

### Why to play

This is a short, opinionated essay on the question: "Why text games? What's the point?"

One might start by asking "why read a book?" Fiction matters. A good story transports the imagination to inhabit other worlds and live lives unlike our own. Stories give shape to realities beyond words, to private joys and griefs we can experience more easily than we can describe in words. At the same time, words are their own kind of art. Good prose is also poetry.

Interactive fiction takes this one step further by building a type of immersion that is impossible in any other medium. Newcomers often struggle with the command parser, but once the logic of it "clicks" and they begin moving through the game world without friction, there is an unparalleled sense that they ARE the protagonist. The underlying simulation of explorable spaces and manipulable objects makes the game-world feel tactile and real, while the free-form command input gives a sensation of genuine free will. The illusion is easily broken, of course, but when it works, the experience is unlike any other.

This free-will, tactile simulation also makes text games fantastic for puzzles. In a graphical game, there are only so many pixels you can click before something happens. In a text game, solutions often require genuine lateral thinking. There is something utterly delightful about puzzling over a problem, getting a flash of insight, and typing a command like PUSH NEWSPAPER INTO DRAINPIPE or TELL ROBERT ABOUT THE ORNITHOPTER that successfully resolves the whole situation.

If you like literature, or you like puzzles, give interactive fiction a try. Don't give up the first moment the command parser doesn't understand; try to find out how the game wants you to interact with it, and you will unlock a whole world of experiences you will never find in another medium.

**FURTHER READING:** "50 Years of Text Games: From Oregon Trail to AI Dungeon", by Aaron A. Reed. 2023, Changeful Tales LLC, ISBN 979-8985966107. 642 pp.

### Finding more games

To find more games, visit the Interactive Fiction Database (IFDB.org). Searching "system:Inform 6" or "tag:punyinform" is a quick way to find games compatible with Zym.

Compatible games usually have the file extension .Z3, .Z4, .Z5, or .Z8. (These represent different versions of the Z-Machine.)

**BLORB FILES:** Many newer Z-code games are distributed as .zblorb files. This is a container format that packages the raw Z-code game with some bibliographic metadata, cover art, etc. Zym does not support Blorb files; to extract the raw Z-code game from a blorb file, you can use the "unblorb.py" command-line tool distributed with Zym:

    python unblorb.py file.zblorb

**INFOCOM GAMES:** The original Infocom games are now owned by Microsoft, which has released Zork I, II, and III for free. Authorized game files for the other titles can be obtained from the original disks (the relevant file usually has the extension .DAT) or from collections such as the Zork Anthology on GOG.com.

**SCOTT ADAMS:** Most of the original Scott Adams / Adventure International games have been converted to Z-code and are available on the IF Archive: ifarchive.org/if-archive/games/zcode/adamsinform.zip. These are very primitive by modern standards, but have a certain charm.

### I6 acceleration

Inform 6 games spend much of their time running small utility routines that do things like check whether an object is a member of a given class. (That routine alone - OC__Cl - accounts for 40-50% of all instructions executed in many Inform 6 games.) It is often possible to get a significant performance boost by replacing these routine calls with single opcodes that do the same calculation in native Z80 machine code.

To do this, run the Z-code file through the "accel.py" command-line tool distributed with Zym:

    python accel.py file.z8

By default, the new patched Z-code file will have the prefix "a_". Patched games will only run in Zym (other interpreters will usually halt with an "illegal opcode" error).

Acceleration improves the performance of most Inform 6 games by 30-60%. Acceleration is performed at your own risk, as it cannot be proven not to break any games.

accel.py requires Python and the Z-code disassembler TXD. A Windows build of TXD is included with Zym; binaries for other systems can be built from the C source available at inform-fiction.org/zmachine/ztools.html.

## Technical

### Technical quirks

Zym follows Z-Machine Standard 1.1, although not all possible features are available.

For efficiency, Zym uses a custom savegame format rather than the Quetzal format used by most modern interpreters. Zym savegames will not load correctly in other interpreters, or vice versa.

Zym does not explicitly trap most Z-machine error states, on the assumption that most published Z-code games should be well-behaved. (The exception is stack overflows, which may actually occur since Zym only provides the minimum 1024-word stack required by the Z-Machine Standard.)

Similarly, certain theoretically-legal but practically-rare edge cases are not supported. In particular, globals are stored "offline" and may not be accessed directly via byte operations on the globals table. Updating the alphabet table during play is also not supported.

If the full path of a file is passed to Zym on the command line (e.g., C:\ZYM.EXE C:\CURSES.Z5), it will attempt to load it immediately after starting. This can be used to create desktop shortcuts to specific games.

### License

Zym II is (C) Copyright 2026, Daniel E. Gaskell. It is released under the MIT License.
