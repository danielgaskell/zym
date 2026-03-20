/* Copyright 2026 Daniel E. Gaskell

Permission is hereby granted, free of charge, to any person obtaining a copy of
this software and associated documentation files (the "Software"), to deal in
the Software without restriction, including without limitation the rights to
use, copy, modify, merge, publish, distribute, sublicense, and/or sell copies
of the Software, and to permit persons to whom the Software is furnished to do
so, subject to the following conditions:

The above copyright notice and this permission notice shall be included in all
copies or substantial portions of the Software.

THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR
IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF MERCHANTABILITY, FITNESS
FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT. IN NO EVENT SHALL THE AUTHORS OR
COPYRIGHT HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER LIABILITY, WHETHER
IN AN ACTION OF CONTRACT, TORT OR OTHERWISE, ARISING FROM, OUT OF OR IN
CONNECTION WITH THE SOFTWARE OR THE USE OR OTHER DEALINGS IN THE SOFTWARE. */

#include <symbos.h>
#include <string.h>
#include <stdlib.h>
#include "cpicker.h"

// includes

#define SCROLLBACK 9*1024

#include "bold.c"
#include "fixed.c"
#include "keys.c"
#include "logo.c"

// constants

#define ALLOC_LEN 16384
#define LMARGIN 4
#define RMARGIN 4
#define TMARGIN 3
#define LINEHEIGHT 9
#define FLINEHEIGHT 8
#define LINELENMAX 255
#define STATUSMAX 20
#define STATUSMAXLINE 64
#define FIXEDWIDTH 5
#define DEFAULT_FONT (char*)-1
#define DEFAULT_FORE COLOR_BLACK
#define DEFAULT_BACK COLOR_WHITE
#define DEFAULT_COLOR ((DEFAULT_FORE << 4) | DEFAULT_BACK)
#define DEFAULT_REVERSE ((DEFAULT_BACK << 4) | DEFAULT_FORE)

#define TERP_BASE (char*)0x0400
#define VARS_BASE (char*)0x0411
#define BUFFER    (char*)0x2000
#define GLOBALS   (char*)0x2300
#define GAME_BASE (char*)0x2D00

#define RPRINT 1
#define RSAVE 2
#define RRESTORE 3
#define RRESTART 4
#define RQUIT 5
#define RIRESTORE 6
#define RSTATUS 7
#define RREAD 8
#define RHLIGHT 9
#define RCOLOR 10
#define RSTREAM 11
#define RINPUT 12
#define RSPLIT 13
#define RCLEAR 14
#define RSCREEN 15
#define RERASE 16
#define RCURSET 17
#define RSCORE 18
#define ROVERFLOW 19
#define RISAVE 20
#define RBUFOUT 21
#define RTCOLOR 22

#define FLAG_COLORAVAIL 1
#define FLAG_PICAVAIL 2
#define FLAG_BOLDAVAIL 4
#define FLAG_ITALICAVAIL 8
#define FLAG_FIXEDAVAIL 16
#define FLAG_SOUNDAVAIL 32
#define FLAG_TIMEDAVAIL 128
#define FLAG_SCRIPT 1
#define FLAG_FORCEFIXED 2
#define FLAG_REDRAW 4
#define FLAG_PICTURES 8
#define FLAG_UNDO 16
#define FLAG_MOUSE 32
#define FLAG_COLOR 64
#define FLAG_SOUND 128
#define FLAG_MENUS 256

#define STYLE_ROMAN 0
#define STYLE_REVERSE 1
#define STYLE_BOLD 2
#define STYLE_ITALIC 4
#define STYLE_FIXED 8

#define MSG_KEY 200
#define MSG_SAVE 201
#define MSG_RESTORE 202

// function prototypes
void unalloc_undo(void);
void disable_undo(void);
void close_tfd(void);
unsigned short flip_endian(unsigned short val);
unsigned char load_game(unsigned char restart);

// window 8x8 icon
_transfer char icon[19] = {0x02, 0x08, 0x08, 0x0F, 0x0F, 0x78, 0xE1, 0x0F, 0x69,
                           0x0F, 0xC3, 0x1E, 0x87, 0x3C, 0x0F, 0x78, 0xE1, 0x0F, 0x0F};

// settings
unsigned char score_notify = 1;
unsigned char undo = 0;
unsigned char tandy = 0;
unsigned char pirated = 0;
unsigned char caching = 1;
unsigned char terpid = 2;

// text and fonts
_data char nullstr[1] = {0};
_data char status_text[STATUSMAX][STATUSMAXLINE+1];
char textbuf[256] = {0};
char wrapbuf[256] = {0};
char* bufptr = &wrapbuf[0];
char* wordptr = &wrapbuf[0];
char* outptr = &output[0];
char* outptrend = &output[0] + sizeof(output);
unsigned char outline = 0;
unsigned short outy = 0;
unsigned char default_fore = DEFAULT_FORE;
unsigned char default_back = DEFAULT_BACK;
unsigned char default_color = DEFAULT_COLOR;
unsigned char default_reverse = DEFAULT_REVERSE;
unsigned char text_style = 0;
unsigned char text_color = DEFAULT_COLOR;
unsigned char status_color = DEFAULT_REVERSE;
unsigned char reg_text_color = DEFAULT_COLOR;
unsigned char screenmode;
unsigned char window = 0;
unsigned char status_cols = 48;
unsigned char status_rows = 0;
unsigned char status_seen = 0;
unsigned char status_x = 0;
unsigned char status_y = 0;
unsigned char status_start[STATUSMAX];
unsigned char status_end[STATUSMAX];
unsigned char fixed_bit = 0;
unsigned char script_bit = 0;
unsigned char stream2 = 0;
unsigned char buffered = 1;
int more_pos = 0;

unsigned long cache_line[6] = {512*1024, 512*1024, 64*1024, 128*1024, 256*1024, 320*1024};

unsigned char color_map[2][13] =
  {{0, 0,
    COLOR_BLACK,   // black
    COLOR_RED,     // red
    COLOR_RED,     // green
    COLOR_ORANGE,  // yellow
    COLOR_RED,     // blue
    COLOR_ORANGE,  // magenta
    COLOR_ORANGE,  // cyan
    COLOR_YELLOW,  // white
    COLOR_ORANGE,  // light gray
    COLOR_RED,     // medium gray
    COLOR_BLACK},  // dark gray
   {0, 0,
    COLOR_BLACK,   // black
    COLOR_LRED,    // red
    COLOR_GREEN,   // green
    COLOR_LYELLOW, // yellow
    COLOR_BLUE,    // blue
    COLOR_MAGENTA, // magenta
    COLOR_CYAN,    // cyan
    COLOR_WHITE,   // white
    COLOR_GRAY,    // light gray
    COLOR_GRAY,    // medium gray
    COLOR_DBLUE}}; // dark gray

// control buffers
_transfer char status[32] = {'R','e','a','d','y',0};
_transfer char input_buf[256];

// menu
_transfer Menu mgame = {7};
_transfer Menu_Entry mgame_load = {MENU_ACTIVE, "Load...", 11};
_transfer Menu_Entry mgame_sep1 = {MENU_SEPARATOR, 0, 12};
_transfer Menu_Entry mgame_save = {MENU_ACTIVE, "Save...", 13};
_transfer Menu_Entry mgame_restore = {MENU_ACTIVE, "Restore...", 14};
_transfer Menu_Entry mgame_trans = {MENU_ACTIVE, "Transcript...", 15};
_transfer Menu_Entry mgame_sep3 = {MENU_SEPARATOR, 0, 16};
_transfer Menu_Entry mgame_exit = {MENU_ACTIVE, "Exit", 17};

_transfer Menu mopt = {1};
_transfer Menu_Entry mopt_opts = {MENU_ACTIVE, "Options...", 21};

_transfer Menu mhelp = {3};
_transfer Menu_Entry mhelp_index = {MENU_ACTIVE, "Index...", 31};
_transfer Menu_Entry mhelp_sep1 = {MENU_SEPARATOR, 0, 32};
_transfer Menu_Entry mhelp_about = {MENU_ACTIVE, "About...", 33};

_transfer Menu mmenu = {3};
_transfer Menu_Entry mmenu_game = {MENU_ACTIVE | MENU_SUBMENU, "Game", (unsigned short)&mgame};
_transfer Menu_Entry mmenu_opt = {MENU_ACTIVE | MENU_SUBMENU, "Options", (unsigned short)&mopt};
_transfer Menu_Entry mmenu_help = {MENU_ACTIVE | MENU_SUBMENU, "?", (unsigned short)&mhelp};

// control extended data
_transfer Ctrl_Text_Ctrl cd_lines[128] =
   {{nullstr, LINELENMAX, DEFAULT_FONT, DEFAULT_COLOR, 0},
    {nullstr, LINELENMAX, DEFAULT_FONT, DEFAULT_COLOR, 0},
    {nullstr, LINELENMAX, DEFAULT_FONT, DEFAULT_COLOR, 0},
    {nullstr, LINELENMAX, DEFAULT_FONT, DEFAULT_COLOR, 0},
    {nullstr, LINELENMAX, DEFAULT_FONT, DEFAULT_COLOR, 0},
    {nullstr, LINELENMAX, DEFAULT_FONT, DEFAULT_COLOR, 0},
    {nullstr, LINELENMAX, DEFAULT_FONT, DEFAULT_COLOR, 0},
    {nullstr, LINELENMAX, DEFAULT_FONT, DEFAULT_COLOR, 0},
    {nullstr, LINELENMAX, DEFAULT_FONT, DEFAULT_COLOR, 0},
    {nullstr, LINELENMAX, DEFAULT_FONT, DEFAULT_COLOR, 0},
    {nullstr, LINELENMAX, DEFAULT_FONT, DEFAULT_COLOR, 0},
    {nullstr, LINELENMAX, DEFAULT_FONT, DEFAULT_COLOR, 0},
    {nullstr, LINELENMAX, DEFAULT_FONT, DEFAULT_COLOR, 0},
    {nullstr, LINELENMAX, DEFAULT_FONT, DEFAULT_COLOR, 0},
    {nullstr, LINELENMAX, DEFAULT_FONT, DEFAULT_COLOR, 0},
    {nullstr, LINELENMAX, DEFAULT_FONT, DEFAULT_COLOR, 0},
    {nullstr, LINELENMAX, DEFAULT_FONT, DEFAULT_COLOR, 0},
    {nullstr, LINELENMAX, DEFAULT_FONT, DEFAULT_COLOR, 0},
    {nullstr, LINELENMAX, DEFAULT_FONT, DEFAULT_COLOR, 0},
    {nullstr, LINELENMAX, DEFAULT_FONT, DEFAULT_COLOR, 0},
    {nullstr, LINELENMAX, DEFAULT_FONT, DEFAULT_COLOR, 0},
    {nullstr, LINELENMAX, DEFAULT_FONT, DEFAULT_COLOR, 0},
    {nullstr, LINELENMAX, DEFAULT_FONT, DEFAULT_COLOR, 0},
    {nullstr, LINELENMAX, DEFAULT_FONT, DEFAULT_COLOR, 0},
    {nullstr, LINELENMAX, DEFAULT_FONT, DEFAULT_COLOR, 0},
    {nullstr, LINELENMAX, DEFAULT_FONT, DEFAULT_COLOR, 0},
    {nullstr, LINELENMAX, DEFAULT_FONT, DEFAULT_COLOR, 0},
    {nullstr, LINELENMAX, DEFAULT_FONT, DEFAULT_COLOR, 0},
    {nullstr, LINELENMAX, DEFAULT_FONT, DEFAULT_COLOR, 0},
    {nullstr, LINELENMAX, DEFAULT_FONT, DEFAULT_COLOR, 0},
    {nullstr, LINELENMAX, DEFAULT_FONT, DEFAULT_COLOR, 0},
    {nullstr, LINELENMAX, DEFAULT_FONT, DEFAULT_COLOR, 0},
    {nullstr, LINELENMAX, DEFAULT_FONT, DEFAULT_COLOR, 0},
    {nullstr, LINELENMAX, DEFAULT_FONT, DEFAULT_COLOR, 0},
    {nullstr, LINELENMAX, DEFAULT_FONT, DEFAULT_COLOR, 0},
    {nullstr, LINELENMAX, DEFAULT_FONT, DEFAULT_COLOR, 0},
    {nullstr, LINELENMAX, DEFAULT_FONT, DEFAULT_COLOR, 0},
    {nullstr, LINELENMAX, DEFAULT_FONT, DEFAULT_COLOR, 0},
    {nullstr, LINELENMAX, DEFAULT_FONT, DEFAULT_COLOR, 0},
    {nullstr, LINELENMAX, DEFAULT_FONT, DEFAULT_COLOR, 0},
    {nullstr, LINELENMAX, DEFAULT_FONT, DEFAULT_COLOR, 0},
    {nullstr, LINELENMAX, DEFAULT_FONT, DEFAULT_COLOR, 0},
    {nullstr, LINELENMAX, DEFAULT_FONT, DEFAULT_COLOR, 0},
    {nullstr, LINELENMAX, DEFAULT_FONT, DEFAULT_COLOR, 0},
    {nullstr, LINELENMAX, DEFAULT_FONT, DEFAULT_COLOR, 0},
    {nullstr, LINELENMAX, DEFAULT_FONT, DEFAULT_COLOR, 0},
    {nullstr, LINELENMAX, DEFAULT_FONT, DEFAULT_COLOR, 0},
    {nullstr, LINELENMAX, DEFAULT_FONT, DEFAULT_COLOR, 0},
    {nullstr, LINELENMAX, DEFAULT_FONT, DEFAULT_COLOR, 0},
    {nullstr, LINELENMAX, DEFAULT_FONT, DEFAULT_COLOR, 0},
    {nullstr, LINELENMAX, DEFAULT_FONT, DEFAULT_COLOR, 0},
    {nullstr, LINELENMAX, DEFAULT_FONT, DEFAULT_COLOR, 0},
    {nullstr, LINELENMAX, DEFAULT_FONT, DEFAULT_COLOR, 0},
    {nullstr, LINELENMAX, DEFAULT_FONT, DEFAULT_COLOR, 0},
    {nullstr, LINELENMAX, DEFAULT_FONT, DEFAULT_COLOR, 0},
    {nullstr, LINELENMAX, DEFAULT_FONT, DEFAULT_COLOR, 0},
    {nullstr, LINELENMAX, DEFAULT_FONT, DEFAULT_COLOR, 0},
    {nullstr, LINELENMAX, DEFAULT_FONT, DEFAULT_COLOR, 0},
    {nullstr, LINELENMAX, DEFAULT_FONT, DEFAULT_COLOR, 0},
    {nullstr, LINELENMAX, DEFAULT_FONT, DEFAULT_COLOR, 0},
    {nullstr, LINELENMAX, DEFAULT_FONT, DEFAULT_COLOR, 0},
    {nullstr, LINELENMAX, DEFAULT_FONT, DEFAULT_COLOR, 0},
    {nullstr, LINELENMAX, DEFAULT_FONT, DEFAULT_COLOR, 0},
    {nullstr, LINELENMAX, DEFAULT_FONT, DEFAULT_COLOR, 0},
    {nullstr, LINELENMAX, DEFAULT_FONT, DEFAULT_COLOR, 0},
    {nullstr, LINELENMAX, DEFAULT_FONT, DEFAULT_COLOR, 0},
    {nullstr, LINELENMAX, DEFAULT_FONT, DEFAULT_COLOR, 0},
    {nullstr, LINELENMAX, DEFAULT_FONT, DEFAULT_COLOR, 0},
    {nullstr, LINELENMAX, DEFAULT_FONT, DEFAULT_COLOR, 0},
    {nullstr, LINELENMAX, DEFAULT_FONT, DEFAULT_COLOR, 0},
    {nullstr, LINELENMAX, DEFAULT_FONT, DEFAULT_COLOR, 0},
    {nullstr, LINELENMAX, DEFAULT_FONT, DEFAULT_COLOR, 0},
    {nullstr, LINELENMAX, DEFAULT_FONT, DEFAULT_COLOR, 0},
    {nullstr, LINELENMAX, DEFAULT_FONT, DEFAULT_COLOR, 0},
    {nullstr, LINELENMAX, DEFAULT_FONT, DEFAULT_COLOR, 0},
    {nullstr, LINELENMAX, DEFAULT_FONT, DEFAULT_COLOR, 0},
    {nullstr, LINELENMAX, DEFAULT_FONT, DEFAULT_COLOR, 0},
    {nullstr, LINELENMAX, DEFAULT_FONT, DEFAULT_COLOR, 0},
    {nullstr, LINELENMAX, DEFAULT_FONT, DEFAULT_COLOR, 0},
    {nullstr, LINELENMAX, DEFAULT_FONT, DEFAULT_COLOR, 0},
    {nullstr, LINELENMAX, DEFAULT_FONT, DEFAULT_COLOR, 0},
    {nullstr, LINELENMAX, DEFAULT_FONT, DEFAULT_COLOR, 0},
    {nullstr, LINELENMAX, DEFAULT_FONT, DEFAULT_COLOR, 0},
    {nullstr, LINELENMAX, DEFAULT_FONT, DEFAULT_COLOR, 0},
    {nullstr, LINELENMAX, DEFAULT_FONT, DEFAULT_COLOR, 0},
    {nullstr, LINELENMAX, DEFAULT_FONT, DEFAULT_COLOR, 0},
    {nullstr, LINELENMAX, DEFAULT_FONT, DEFAULT_COLOR, 0},
    {nullstr, LINELENMAX, DEFAULT_FONT, DEFAULT_COLOR, 0},
    {nullstr, LINELENMAX, DEFAULT_FONT, DEFAULT_COLOR, 0},
    {nullstr, LINELENMAX, DEFAULT_FONT, DEFAULT_COLOR, 0},
    {nullstr, LINELENMAX, DEFAULT_FONT, DEFAULT_COLOR, 0},
    {nullstr, LINELENMAX, DEFAULT_FONT, DEFAULT_COLOR, 0},
    {nullstr, LINELENMAX, DEFAULT_FONT, DEFAULT_COLOR, 0},
    {nullstr, LINELENMAX, DEFAULT_FONT, DEFAULT_COLOR, 0},
    {nullstr, LINELENMAX, DEFAULT_FONT, DEFAULT_COLOR, 0},
    {nullstr, LINELENMAX, DEFAULT_FONT, DEFAULT_COLOR, 0},
    {nullstr, LINELENMAX, DEFAULT_FONT, DEFAULT_COLOR, 0},
    {nullstr, LINELENMAX, DEFAULT_FONT, DEFAULT_COLOR, 0},
    {nullstr, LINELENMAX, DEFAULT_FONT, DEFAULT_COLOR, 0},
    {nullstr, LINELENMAX, DEFAULT_FONT, DEFAULT_COLOR, 0},
    {nullstr, LINELENMAX, DEFAULT_FONT, DEFAULT_COLOR, 0},
    {nullstr, LINELENMAX, DEFAULT_FONT, DEFAULT_COLOR, 0},
    {nullstr, LINELENMAX, DEFAULT_FONT, DEFAULT_COLOR, 0},
    {nullstr, LINELENMAX, DEFAULT_FONT, DEFAULT_COLOR, 0},
    {nullstr, LINELENMAX, DEFAULT_FONT, DEFAULT_COLOR, 0},
    {nullstr, LINELENMAX, DEFAULT_FONT, DEFAULT_COLOR, 0},
    {nullstr, LINELENMAX, DEFAULT_FONT, DEFAULT_COLOR, 0},
    {nullstr, LINELENMAX, DEFAULT_FONT, DEFAULT_COLOR, 0},
    {nullstr, LINELENMAX, DEFAULT_FONT, DEFAULT_COLOR, 0},
    {nullstr, LINELENMAX, DEFAULT_FONT, DEFAULT_COLOR, 0},
    {nullstr, LINELENMAX, DEFAULT_FONT, DEFAULT_COLOR, 0},
    {nullstr, LINELENMAX, DEFAULT_FONT, DEFAULT_COLOR, 0},
    {nullstr, LINELENMAX, DEFAULT_FONT, DEFAULT_COLOR, 0},
    {nullstr, LINELENMAX, DEFAULT_FONT, DEFAULT_COLOR, 0},
    {nullstr, LINELENMAX, DEFAULT_FONT, DEFAULT_COLOR, 0},
    {nullstr, LINELENMAX, DEFAULT_FONT, DEFAULT_COLOR, 0},
    {nullstr, LINELENMAX, DEFAULT_FONT, DEFAULT_COLOR, 0},
    {nullstr, LINELENMAX, DEFAULT_FONT, DEFAULT_COLOR, 0},
    {nullstr, LINELENMAX, DEFAULT_FONT, DEFAULT_COLOR, 0},
    {nullstr, LINELENMAX, DEFAULT_FONT, DEFAULT_COLOR, 0},
    {nullstr, LINELENMAX, DEFAULT_FONT, DEFAULT_COLOR, 0},
    {nullstr, LINELENMAX, DEFAULT_FONT, DEFAULT_COLOR, 0},
    {nullstr, LINELENMAX, DEFAULT_FONT, DEFAULT_COLOR, 0},
    {nullstr, LINELENMAX, DEFAULT_FONT, DEFAULT_COLOR, 0},
    {nullstr, LINELENMAX, DEFAULT_FONT, DEFAULT_COLOR, 0},
    {nullstr, LINELENMAX, DEFAULT_FONT, DEFAULT_COLOR, 0},
    {nullstr, LINELENMAX, DEFAULT_FONT, DEFAULT_COLOR, 0},
    {nullstr, LINELENMAX, DEFAULT_FONT, DEFAULT_COLOR, 0}};
_transfer Ctrl_Text_Font cd_float[20] =
   {{nullstr, DEFAULT_REVERSE, ALIGN_LEFT | TEXT_16COLOR, &fixed[0]},
    {nullstr, DEFAULT_REVERSE, ALIGN_LEFT | TEXT_16COLOR, &fixed[0]},
    {nullstr, DEFAULT_REVERSE, ALIGN_LEFT | TEXT_16COLOR, &fixed[0]},
    {nullstr, DEFAULT_REVERSE, ALIGN_LEFT | TEXT_16COLOR, &fixed[0]},
    {nullstr, DEFAULT_REVERSE, ALIGN_LEFT | TEXT_16COLOR, &fixed[0]},
    {nullstr, DEFAULT_REVERSE, ALIGN_LEFT | TEXT_16COLOR, &fixed[0]},
    {nullstr, DEFAULT_REVERSE, ALIGN_LEFT | TEXT_16COLOR, &fixed[0]},
    {nullstr, DEFAULT_REVERSE, ALIGN_LEFT | TEXT_16COLOR, &fixed[0]},
    {nullstr, DEFAULT_REVERSE, ALIGN_LEFT | TEXT_16COLOR, &fixed[0]},
    {nullstr, DEFAULT_REVERSE, ALIGN_LEFT | TEXT_16COLOR, &fixed[0]},
    {nullstr, DEFAULT_REVERSE, ALIGN_LEFT | TEXT_16COLOR, &fixed[0]},
    {nullstr, DEFAULT_REVERSE, ALIGN_LEFT | TEXT_16COLOR, &fixed[0]},
    {nullstr, DEFAULT_REVERSE, ALIGN_LEFT | TEXT_16COLOR, &fixed[0]},
    {nullstr, DEFAULT_REVERSE, ALIGN_LEFT | TEXT_16COLOR, &fixed[0]},
    {nullstr, DEFAULT_REVERSE, ALIGN_LEFT | TEXT_16COLOR, &fixed[0]},
    {nullstr, DEFAULT_REVERSE, ALIGN_LEFT | TEXT_16COLOR, &fixed[0]},
    {nullstr, DEFAULT_REVERSE, ALIGN_LEFT | TEXT_16COLOR, &fixed[0]},
    {nullstr, DEFAULT_REVERSE, ALIGN_LEFT | TEXT_16COLOR, &fixed[0]},
    {nullstr, DEFAULT_REVERSE, ALIGN_LEFT | TEXT_16COLOR, &fixed[0]},
    {nullstr, DEFAULT_REVERSE, ALIGN_LEFT | TEXT_16COLOR, &fixed[0]}};
_transfer Ctrl_Text cd_more = {"[MORE]", DEFAULT_COLOR, ALIGN_LEFT | TEXT_16COLOR};

_transfer Ctrl_Text_Font cdt_lines[20] =
   {{&status_text[0][0], DEFAULT_REVERSE, ALIGN_LEFT | TEXT_16COLOR, &fixed[0]},
    {&status_text[1][0], DEFAULT_REVERSE, ALIGN_LEFT | TEXT_16COLOR, &fixed[0]},
    {&status_text[2][0], DEFAULT_REVERSE, ALIGN_LEFT | TEXT_16COLOR, &fixed[0]},
    {&status_text[3][0], DEFAULT_REVERSE, ALIGN_LEFT | TEXT_16COLOR, &fixed[0]},
    {&status_text[4][0], DEFAULT_REVERSE, ALIGN_LEFT | TEXT_16COLOR, &fixed[0]},
    {&status_text[5][0], DEFAULT_REVERSE, ALIGN_LEFT | TEXT_16COLOR, &fixed[0]},
    {&status_text[6][0], DEFAULT_REVERSE, ALIGN_LEFT | TEXT_16COLOR, &fixed[0]},
    {&status_text[7][0], DEFAULT_REVERSE, ALIGN_LEFT | TEXT_16COLOR, &fixed[0]},
    {&status_text[8][0], DEFAULT_REVERSE, ALIGN_LEFT | TEXT_16COLOR, &fixed[0]},
    {&status_text[9][0], DEFAULT_REVERSE, ALIGN_LEFT | TEXT_16COLOR, &fixed[0]},
    {&status_text[10][0], DEFAULT_REVERSE, ALIGN_LEFT | TEXT_16COLOR, &fixed[0]},
    {&status_text[11][0], DEFAULT_REVERSE, ALIGN_LEFT | TEXT_16COLOR, &fixed[0]},
    {&status_text[12][0], DEFAULT_REVERSE, ALIGN_LEFT | TEXT_16COLOR, &fixed[0]},
    {&status_text[13][0], DEFAULT_REVERSE, ALIGN_LEFT | TEXT_16COLOR, &fixed[0]},
    {&status_text[14][0], DEFAULT_REVERSE, ALIGN_LEFT | TEXT_16COLOR, &fixed[0]},
    {&status_text[15][0], DEFAULT_REVERSE, ALIGN_LEFT | TEXT_16COLOR, &fixed[0]},
    {&status_text[16][0], DEFAULT_REVERSE, ALIGN_LEFT | TEXT_16COLOR, &fixed[0]},
    {&status_text[17][0], DEFAULT_REVERSE, ALIGN_LEFT | TEXT_16COLOR, &fixed[0]},
    {&status_text[18][0], DEFAULT_REVERSE, ALIGN_LEFT | TEXT_16COLOR, &fixed[0]},
    {&status_text[19][0], DEFAULT_REVERSE, ALIGN_LEFT | TEXT_16COLOR, &fixed[0]}};
_transfer Ctrl_Input cd_input = {input_buf+2, 0, 0, 0, 0, 128, INPUT_ALTCOLS, DEFAULT_COLOR, (DEFAULT_BACK << 4) | DEFAULT_BACK};

// logo controls
_transfer Ctrl cl_area = {0, C_AREA, -1, COLOR_WHITE | AREA_16COLOR, 0, 0, 10000, 10000};
_transfer Ctrl cl_logo = {1, C_IMAGE_EXT, -1, (unsigned short)output + 2, 62, 27, 116, 74};

_transfer Calc_Rule clr_area = {0, 0, 1, 0, 0, 1, 0, 1, 1, 0, 1, 1};
_transfer Calc_Rule clr_logo = {-58, 1, 2, -37, 1, 2, 116, 0, 1, 74, 0, 1};

// main controls
_transfer Ctrl c_area = {0, C_AREA, -1, COLOR_WHITE | AREA_16COLOR, 0, 0, 10000, 10000};
_transfer Ctrl c_lines[128] =
   {{1, C_TEXT_CTRL, -1, (unsigned short)&cd_lines[0], LMARGIN, TMARGIN+LINEHEIGHT*0, 10000, LINEHEIGHT},
    {2, C_TEXT_CTRL, -1, (unsigned short)&cd_lines[1], LMARGIN, TMARGIN+LINEHEIGHT*1, 10000, LINEHEIGHT},
    {3, C_TEXT_CTRL, -1, (unsigned short)&cd_lines[2], LMARGIN, TMARGIN+LINEHEIGHT*2, 10000, LINEHEIGHT},
    {4, C_TEXT_CTRL, -1, (unsigned short)&cd_lines[3], LMARGIN, TMARGIN+LINEHEIGHT*3, 10000, LINEHEIGHT},
    {5, C_TEXT_CTRL, -1, (unsigned short)&cd_lines[4], LMARGIN, TMARGIN+LINEHEIGHT*4, 10000, LINEHEIGHT},
    {6, C_TEXT_CTRL, -1, (unsigned short)&cd_lines[5], LMARGIN, TMARGIN+LINEHEIGHT*5, 10000, LINEHEIGHT},
    {7, C_TEXT_CTRL, -1, (unsigned short)&cd_lines[6], LMARGIN, TMARGIN+LINEHEIGHT*6, 10000, LINEHEIGHT},
    {8, C_TEXT_CTRL, -1, (unsigned short)&cd_lines[7], LMARGIN, TMARGIN+LINEHEIGHT*7, 10000, LINEHEIGHT},
    {9, C_TEXT_CTRL, -1, (unsigned short)&cd_lines[8], LMARGIN, TMARGIN+LINEHEIGHT*8, 10000, LINEHEIGHT},
    {10, C_TEXT_CTRL, -1, (unsigned short)&cd_lines[9], LMARGIN, TMARGIN+LINEHEIGHT*9, 10000, LINEHEIGHT},
    {11, C_TEXT_CTRL, -1, (unsigned short)&cd_lines[10], LMARGIN, TMARGIN+LINEHEIGHT*10, 10000, LINEHEIGHT},
    {12, C_TEXT_CTRL, -1, (unsigned short)&cd_lines[11], LMARGIN, TMARGIN+LINEHEIGHT*11, 10000, LINEHEIGHT},
    {13, C_TEXT_CTRL, -1, (unsigned short)&cd_lines[12], LMARGIN, TMARGIN+LINEHEIGHT*12, 10000, LINEHEIGHT},
    {14, C_TEXT_CTRL, -1, (unsigned short)&cd_lines[13], LMARGIN, TMARGIN+LINEHEIGHT*13, 10000, LINEHEIGHT},
    {15, C_TEXT_CTRL, -1, (unsigned short)&cd_lines[14], LMARGIN, TMARGIN+LINEHEIGHT*14, 10000, LINEHEIGHT},
    {16, C_TEXT_CTRL, -1, (unsigned short)&cd_lines[15], LMARGIN, TMARGIN+LINEHEIGHT*15, 10000, LINEHEIGHT},
    {17, C_TEXT_CTRL, -1, (unsigned short)&cd_lines[16], LMARGIN, TMARGIN+LINEHEIGHT*16, 10000, LINEHEIGHT},
    {18, C_TEXT_CTRL, -1, (unsigned short)&cd_lines[17], LMARGIN, TMARGIN+LINEHEIGHT*17, 10000, LINEHEIGHT},
    {19, C_TEXT_CTRL, -1, (unsigned short)&cd_lines[18], LMARGIN, TMARGIN+LINEHEIGHT*18, 10000, LINEHEIGHT},
    {20, C_TEXT_CTRL, -1, (unsigned short)&cd_lines[19], LMARGIN, TMARGIN+LINEHEIGHT*19, 10000, LINEHEIGHT},
    {21, C_TEXT_CTRL, -1, (unsigned short)&cd_lines[20], LMARGIN, TMARGIN+LINEHEIGHT*20, 10000, LINEHEIGHT},
    {22, C_TEXT_CTRL, -1, (unsigned short)&cd_lines[21], LMARGIN, TMARGIN+LINEHEIGHT*21, 10000, LINEHEIGHT},
    {23, C_TEXT_CTRL, -1, (unsigned short)&cd_lines[22], LMARGIN, TMARGIN+LINEHEIGHT*22, 10000, LINEHEIGHT},
    {24, C_TEXT_CTRL, -1, (unsigned short)&cd_lines[23], LMARGIN, TMARGIN+LINEHEIGHT*23, 10000, LINEHEIGHT},
    {25, C_TEXT_CTRL, -1, (unsigned short)&cd_lines[24], LMARGIN, TMARGIN+LINEHEIGHT*24, 10000, LINEHEIGHT},
    {26, C_TEXT_CTRL, -1, (unsigned short)&cd_lines[25], LMARGIN, TMARGIN+LINEHEIGHT*25, 10000, LINEHEIGHT},
    {27, C_TEXT_CTRL, -1, (unsigned short)&cd_lines[26], LMARGIN, TMARGIN+LINEHEIGHT*26, 10000, LINEHEIGHT},
    {28, C_TEXT_CTRL, -1, (unsigned short)&cd_lines[27], LMARGIN, TMARGIN+LINEHEIGHT*27, 10000, LINEHEIGHT},
    {29, C_TEXT_CTRL, -1, (unsigned short)&cd_lines[28], LMARGIN, TMARGIN+LINEHEIGHT*28, 10000, LINEHEIGHT},
    {30, C_TEXT_CTRL, -1, (unsigned short)&cd_lines[29], LMARGIN, TMARGIN+LINEHEIGHT*29, 10000, LINEHEIGHT},
    {31, C_TEXT_CTRL, -1, (unsigned short)&cd_lines[30], LMARGIN, TMARGIN+LINEHEIGHT*30, 10000, LINEHEIGHT},
    {32, C_TEXT_CTRL, -1, (unsigned short)&cd_lines[31], LMARGIN, TMARGIN+LINEHEIGHT*31, 10000, LINEHEIGHT},
    {33, C_TEXT_CTRL, -1, (unsigned short)&cd_lines[32], LMARGIN, TMARGIN+LINEHEIGHT*32, 10000, LINEHEIGHT},
    {34, C_TEXT_CTRL, -1, (unsigned short)&cd_lines[33], LMARGIN, TMARGIN+LINEHEIGHT*33, 10000, LINEHEIGHT},
    {35, C_TEXT_CTRL, -1, (unsigned short)&cd_lines[34], LMARGIN, TMARGIN+LINEHEIGHT*34, 10000, LINEHEIGHT},
    {36, C_TEXT_CTRL, -1, (unsigned short)&cd_lines[35], LMARGIN, TMARGIN+LINEHEIGHT*35, 10000, LINEHEIGHT},
    {37, C_TEXT_CTRL, -1, (unsigned short)&cd_lines[36], LMARGIN, TMARGIN+LINEHEIGHT*36, 10000, LINEHEIGHT},
    {38, C_TEXT_CTRL, -1, (unsigned short)&cd_lines[37], LMARGIN, TMARGIN+LINEHEIGHT*37, 10000, LINEHEIGHT},
    {39, C_TEXT_CTRL, -1, (unsigned short)&cd_lines[38], LMARGIN, TMARGIN+LINEHEIGHT*38, 10000, LINEHEIGHT},
    {40, C_TEXT_CTRL, -1, (unsigned short)&cd_lines[39], LMARGIN, TMARGIN+LINEHEIGHT*39, 10000, LINEHEIGHT},
    {41, C_TEXT_CTRL, -1, (unsigned short)&cd_lines[40], LMARGIN, TMARGIN+LINEHEIGHT*40, 10000, LINEHEIGHT},
    {42, C_TEXT_CTRL, -1, (unsigned short)&cd_lines[41], LMARGIN, TMARGIN+LINEHEIGHT*41, 10000, LINEHEIGHT},
    {43, C_TEXT_CTRL, -1, (unsigned short)&cd_lines[42], LMARGIN, TMARGIN+LINEHEIGHT*42, 10000, LINEHEIGHT},
    {44, C_TEXT_CTRL, -1, (unsigned short)&cd_lines[43], LMARGIN, TMARGIN+LINEHEIGHT*43, 10000, LINEHEIGHT},
    {45, C_TEXT_CTRL, -1, (unsigned short)&cd_lines[44], LMARGIN, TMARGIN+LINEHEIGHT*44, 10000, LINEHEIGHT},
    {46, C_TEXT_CTRL, -1, (unsigned short)&cd_lines[45], LMARGIN, TMARGIN+LINEHEIGHT*45, 10000, LINEHEIGHT},
    {47, C_TEXT_CTRL, -1, (unsigned short)&cd_lines[46], LMARGIN, TMARGIN+LINEHEIGHT*46, 10000, LINEHEIGHT},
    {48, C_TEXT_CTRL, -1, (unsigned short)&cd_lines[47], LMARGIN, TMARGIN+LINEHEIGHT*47, 10000, LINEHEIGHT},
    {49, C_TEXT_CTRL, -1, (unsigned short)&cd_lines[48], LMARGIN, TMARGIN+LINEHEIGHT*48, 10000, LINEHEIGHT},
    {50, C_TEXT_CTRL, -1, (unsigned short)&cd_lines[49], LMARGIN, TMARGIN+LINEHEIGHT*49, 10000, LINEHEIGHT},
    {51, C_TEXT_CTRL, -1, (unsigned short)&cd_lines[50], LMARGIN, TMARGIN+LINEHEIGHT*50, 10000, LINEHEIGHT},
    {52, C_TEXT_CTRL, -1, (unsigned short)&cd_lines[51], LMARGIN, TMARGIN+LINEHEIGHT*51, 10000, LINEHEIGHT},
    {53, C_TEXT_CTRL, -1, (unsigned short)&cd_lines[52], LMARGIN, TMARGIN+LINEHEIGHT*52, 10000, LINEHEIGHT},
    {54, C_TEXT_CTRL, -1, (unsigned short)&cd_lines[53], LMARGIN, TMARGIN+LINEHEIGHT*53, 10000, LINEHEIGHT},
    {55, C_TEXT_CTRL, -1, (unsigned short)&cd_lines[54], LMARGIN, TMARGIN+LINEHEIGHT*54, 10000, LINEHEIGHT},
    {56, C_TEXT_CTRL, -1, (unsigned short)&cd_lines[55], LMARGIN, TMARGIN+LINEHEIGHT*55, 10000, LINEHEIGHT},
    {57, C_TEXT_CTRL, -1, (unsigned short)&cd_lines[56], LMARGIN, TMARGIN+LINEHEIGHT*56, 10000, LINEHEIGHT},
    {58, C_TEXT_CTRL, -1, (unsigned short)&cd_lines[57], LMARGIN, TMARGIN+LINEHEIGHT*57, 10000, LINEHEIGHT},
    {59, C_TEXT_CTRL, -1, (unsigned short)&cd_lines[58], LMARGIN, TMARGIN+LINEHEIGHT*58, 10000, LINEHEIGHT},
    {60, C_TEXT_CTRL, -1, (unsigned short)&cd_lines[59], LMARGIN, TMARGIN+LINEHEIGHT*59, 10000, LINEHEIGHT},
    {61, C_TEXT_CTRL, -1, (unsigned short)&cd_lines[60], LMARGIN, TMARGIN+LINEHEIGHT*60, 10000, LINEHEIGHT},
    {62, C_TEXT_CTRL, -1, (unsigned short)&cd_lines[61], LMARGIN, TMARGIN+LINEHEIGHT*61, 10000, LINEHEIGHT},
    {63, C_TEXT_CTRL, -1, (unsigned short)&cd_lines[62], LMARGIN, TMARGIN+LINEHEIGHT*62, 10000, LINEHEIGHT},
    {64, C_TEXT_CTRL, -1, (unsigned short)&cd_lines[63], LMARGIN, TMARGIN+LINEHEIGHT*63, 10000, LINEHEIGHT},
    {65, C_TEXT_CTRL, -1, (unsigned short)&cd_lines[64], LMARGIN, TMARGIN+LINEHEIGHT*64, 10000, LINEHEIGHT},
    {66, C_TEXT_CTRL, -1, (unsigned short)&cd_lines[65], LMARGIN, TMARGIN+LINEHEIGHT*65, 10000, LINEHEIGHT},
    {67, C_TEXT_CTRL, -1, (unsigned short)&cd_lines[66], LMARGIN, TMARGIN+LINEHEIGHT*66, 10000, LINEHEIGHT},
    {68, C_TEXT_CTRL, -1, (unsigned short)&cd_lines[67], LMARGIN, TMARGIN+LINEHEIGHT*67, 10000, LINEHEIGHT},
    {69, C_TEXT_CTRL, -1, (unsigned short)&cd_lines[68], LMARGIN, TMARGIN+LINEHEIGHT*68, 10000, LINEHEIGHT},
    {70, C_TEXT_CTRL, -1, (unsigned short)&cd_lines[69], LMARGIN, TMARGIN+LINEHEIGHT*69, 10000, LINEHEIGHT},
    {71, C_TEXT_CTRL, -1, (unsigned short)&cd_lines[70], LMARGIN, TMARGIN+LINEHEIGHT*70, 10000, LINEHEIGHT},
    {72, C_TEXT_CTRL, -1, (unsigned short)&cd_lines[71], LMARGIN, TMARGIN+LINEHEIGHT*71, 10000, LINEHEIGHT},
    {73, C_TEXT_CTRL, -1, (unsigned short)&cd_lines[72], LMARGIN, TMARGIN+LINEHEIGHT*72, 10000, LINEHEIGHT},
    {74, C_TEXT_CTRL, -1, (unsigned short)&cd_lines[73], LMARGIN, TMARGIN+LINEHEIGHT*73, 10000, LINEHEIGHT},
    {75, C_TEXT_CTRL, -1, (unsigned short)&cd_lines[74], LMARGIN, TMARGIN+LINEHEIGHT*74, 10000, LINEHEIGHT},
    {76, C_TEXT_CTRL, -1, (unsigned short)&cd_lines[75], LMARGIN, TMARGIN+LINEHEIGHT*75, 10000, LINEHEIGHT},
    {77, C_TEXT_CTRL, -1, (unsigned short)&cd_lines[76], LMARGIN, TMARGIN+LINEHEIGHT*76, 10000, LINEHEIGHT},
    {78, C_TEXT_CTRL, -1, (unsigned short)&cd_lines[77], LMARGIN, TMARGIN+LINEHEIGHT*77, 10000, LINEHEIGHT},
    {79, C_TEXT_CTRL, -1, (unsigned short)&cd_lines[78], LMARGIN, TMARGIN+LINEHEIGHT*78, 10000, LINEHEIGHT},
    {80, C_TEXT_CTRL, -1, (unsigned short)&cd_lines[79], LMARGIN, TMARGIN+LINEHEIGHT*79, 10000, LINEHEIGHT},
    {81, C_TEXT_CTRL, -1, (unsigned short)&cd_lines[80], LMARGIN, TMARGIN+LINEHEIGHT*80, 10000, LINEHEIGHT},
    {82, C_TEXT_CTRL, -1, (unsigned short)&cd_lines[81], LMARGIN, TMARGIN+LINEHEIGHT*81, 10000, LINEHEIGHT},
    {83, C_TEXT_CTRL, -1, (unsigned short)&cd_lines[82], LMARGIN, TMARGIN+LINEHEIGHT*82, 10000, LINEHEIGHT},
    {84, C_TEXT_CTRL, -1, (unsigned short)&cd_lines[83], LMARGIN, TMARGIN+LINEHEIGHT*83, 10000, LINEHEIGHT},
    {85, C_TEXT_CTRL, -1, (unsigned short)&cd_lines[84], LMARGIN, TMARGIN+LINEHEIGHT*84, 10000, LINEHEIGHT},
    {86, C_TEXT_CTRL, -1, (unsigned short)&cd_lines[85], LMARGIN, TMARGIN+LINEHEIGHT*85, 10000, LINEHEIGHT},
    {87, C_TEXT_CTRL, -1, (unsigned short)&cd_lines[86], LMARGIN, TMARGIN+LINEHEIGHT*86, 10000, LINEHEIGHT},
    {88, C_TEXT_CTRL, -1, (unsigned short)&cd_lines[87], LMARGIN, TMARGIN+LINEHEIGHT*87, 10000, LINEHEIGHT},
    {89, C_TEXT_CTRL, -1, (unsigned short)&cd_lines[88], LMARGIN, TMARGIN+LINEHEIGHT*88, 10000, LINEHEIGHT},
    {90, C_TEXT_CTRL, -1, (unsigned short)&cd_lines[89], LMARGIN, TMARGIN+LINEHEIGHT*89, 10000, LINEHEIGHT},
    {91, C_TEXT_CTRL, -1, (unsigned short)&cd_lines[90], LMARGIN, TMARGIN+LINEHEIGHT*90, 10000, LINEHEIGHT},
    {92, C_TEXT_CTRL, -1, (unsigned short)&cd_lines[91], LMARGIN, TMARGIN+LINEHEIGHT*91, 10000, LINEHEIGHT},
    {93, C_TEXT_CTRL, -1, (unsigned short)&cd_lines[92], LMARGIN, TMARGIN+LINEHEIGHT*92, 10000, LINEHEIGHT},
    {94, C_TEXT_CTRL, -1, (unsigned short)&cd_lines[93], LMARGIN, TMARGIN+LINEHEIGHT*93, 10000, LINEHEIGHT},
    {95, C_TEXT_CTRL, -1, (unsigned short)&cd_lines[94], LMARGIN, TMARGIN+LINEHEIGHT*94, 10000, LINEHEIGHT},
    {96, C_TEXT_CTRL, -1, (unsigned short)&cd_lines[95], LMARGIN, TMARGIN+LINEHEIGHT*95, 10000, LINEHEIGHT},
    {97, C_TEXT_CTRL, -1, (unsigned short)&cd_lines[96], LMARGIN, TMARGIN+LINEHEIGHT*96, 10000, LINEHEIGHT},
    {98, C_TEXT_CTRL, -1, (unsigned short)&cd_lines[97], LMARGIN, TMARGIN+LINEHEIGHT*97, 10000, LINEHEIGHT},
    {99, C_TEXT_CTRL, -1, (unsigned short)&cd_lines[98], LMARGIN, TMARGIN+LINEHEIGHT*98, 10000, LINEHEIGHT},
    {100, C_TEXT_CTRL, -1, (unsigned short)&cd_lines[99], LMARGIN, TMARGIN+LINEHEIGHT*99, 10000, LINEHEIGHT},
    {101, C_TEXT_CTRL, -1, (unsigned short)&cd_lines[100], LMARGIN, TMARGIN+LINEHEIGHT*100, 10000, LINEHEIGHT},
    {102, C_TEXT_CTRL, -1, (unsigned short)&cd_lines[101], LMARGIN, TMARGIN+LINEHEIGHT*101, 10000, LINEHEIGHT},
    {103, C_TEXT_CTRL, -1, (unsigned short)&cd_lines[102], LMARGIN, TMARGIN+LINEHEIGHT*102, 10000, LINEHEIGHT},
    {104, C_TEXT_CTRL, -1, (unsigned short)&cd_lines[103], LMARGIN, TMARGIN+LINEHEIGHT*103, 10000, LINEHEIGHT},
    {105, C_TEXT_CTRL, -1, (unsigned short)&cd_lines[104], LMARGIN, TMARGIN+LINEHEIGHT*104, 10000, LINEHEIGHT},
    {106, C_TEXT_CTRL, -1, (unsigned short)&cd_lines[105], LMARGIN, TMARGIN+LINEHEIGHT*105, 10000, LINEHEIGHT},
    {107, C_TEXT_CTRL, -1, (unsigned short)&cd_lines[106], LMARGIN, TMARGIN+LINEHEIGHT*106, 10000, LINEHEIGHT},
    {108, C_TEXT_CTRL, -1, (unsigned short)&cd_lines[107], LMARGIN, TMARGIN+LINEHEIGHT*107, 10000, LINEHEIGHT},
    {109, C_TEXT_CTRL, -1, (unsigned short)&cd_lines[108], LMARGIN, TMARGIN+LINEHEIGHT*108, 10000, LINEHEIGHT},
    {110, C_TEXT_CTRL, -1, (unsigned short)&cd_lines[109], LMARGIN, TMARGIN+LINEHEIGHT*109, 10000, LINEHEIGHT},
    {111, C_TEXT_CTRL, -1, (unsigned short)&cd_lines[110], LMARGIN, TMARGIN+LINEHEIGHT*110, 10000, LINEHEIGHT},
    {112, C_TEXT_CTRL, -1, (unsigned short)&cd_lines[111], LMARGIN, TMARGIN+LINEHEIGHT*111, 10000, LINEHEIGHT},
    {113, C_TEXT_CTRL, -1, (unsigned short)&cd_lines[112], LMARGIN, TMARGIN+LINEHEIGHT*112, 10000, LINEHEIGHT},
    {114, C_TEXT_CTRL, -1, (unsigned short)&cd_lines[113], LMARGIN, TMARGIN+LINEHEIGHT*113, 10000, LINEHEIGHT},
    {115, C_TEXT_CTRL, -1, (unsigned short)&cd_lines[114], LMARGIN, TMARGIN+LINEHEIGHT*114, 10000, LINEHEIGHT},
    {116, C_TEXT_CTRL, -1, (unsigned short)&cd_lines[115], LMARGIN, TMARGIN+LINEHEIGHT*115, 10000, LINEHEIGHT},
    {117, C_TEXT_CTRL, -1, (unsigned short)&cd_lines[116], LMARGIN, TMARGIN+LINEHEIGHT*116, 10000, LINEHEIGHT},
    {118, C_TEXT_CTRL, -1, (unsigned short)&cd_lines[117], LMARGIN, TMARGIN+LINEHEIGHT*117, 10000, LINEHEIGHT},
    {119, C_TEXT_CTRL, -1, (unsigned short)&cd_lines[118], LMARGIN, TMARGIN+LINEHEIGHT*118, 10000, LINEHEIGHT},
    {120, C_TEXT_CTRL, -1, (unsigned short)&cd_lines[119], LMARGIN, TMARGIN+LINEHEIGHT*119, 10000, LINEHEIGHT},
    {121, C_TEXT_CTRL, -1, (unsigned short)&cd_lines[120], LMARGIN, TMARGIN+LINEHEIGHT*120, 10000, LINEHEIGHT},
    {122, C_TEXT_CTRL, -1, (unsigned short)&cd_lines[121], LMARGIN, TMARGIN+LINEHEIGHT*121, 10000, LINEHEIGHT},
    {123, C_TEXT_CTRL, -1, (unsigned short)&cd_lines[122], LMARGIN, TMARGIN+LINEHEIGHT*122, 10000, LINEHEIGHT},
    {124, C_TEXT_CTRL, -1, (unsigned short)&cd_lines[123], LMARGIN, TMARGIN+LINEHEIGHT*123, 10000, LINEHEIGHT},
    {125, C_TEXT_CTRL, -1, (unsigned short)&cd_lines[124], LMARGIN, TMARGIN+LINEHEIGHT*124, 10000, LINEHEIGHT},
    {126, C_TEXT_CTRL, -1, (unsigned short)&cd_lines[125], LMARGIN, TMARGIN+LINEHEIGHT*125, 10000, LINEHEIGHT},
    {127, C_TEXT_CTRL, -1, (unsigned short)&cd_lines[126], LMARGIN, TMARGIN+LINEHEIGHT*126, 10000, LINEHEIGHT},
    {128, C_TEXT_CTRL, -1, (unsigned short)&cd_lines[127], LMARGIN, TMARGIN+LINEHEIGHT*127, 10000, LINEHEIGHT}};
_transfer Ctrl c_input = {129, C_INPUT, -1, (unsigned short)&cd_input, LMARGIN-2, TMARGIN+LINEHEIGHT*128, 10000, 12};
_transfer Ctrl c_more = {130, C_TEXT, -1, (unsigned short)&cd_more, 0, 10000, 28, FLINEHEIGHT};
_transfer Ctrl c_float[20] =
   {{131, C_TEXT_FONT, -1, (unsigned short)&cd_float[0], 0, 0, 0, FLINEHEIGHT},
    {132, C_TEXT_FONT, -1, (unsigned short)&cd_float[1], 0, 0, 0, FLINEHEIGHT},
    {133, C_TEXT_FONT, -1, (unsigned short)&cd_float[2], 0, 0, 0, FLINEHEIGHT},
    {134, C_TEXT_FONT, -1, (unsigned short)&cd_float[3], 0, 0, 0, FLINEHEIGHT},
    {135, C_TEXT_FONT, -1, (unsigned short)&cd_float[4], 0, 0, 0, FLINEHEIGHT},
    {136, C_TEXT_FONT, -1, (unsigned short)&cd_float[5], 0, 0, 0, FLINEHEIGHT},
    {137, C_TEXT_FONT, -1, (unsigned short)&cd_float[6], 0, 0, 0, FLINEHEIGHT},
    {138, C_TEXT_FONT, -1, (unsigned short)&cd_float[7], 0, 0, 0, FLINEHEIGHT},
    {139, C_TEXT_FONT, -1, (unsigned short)&cd_float[8], 0, 0, 0, FLINEHEIGHT},
    {140, C_TEXT_FONT, -1, (unsigned short)&cd_float[9], 0, 0, 0, FLINEHEIGHT},
    {141, C_TEXT_FONT, -1, (unsigned short)&cd_float[10], 0, 0, 0, FLINEHEIGHT},
    {142, C_TEXT_FONT, -1, (unsigned short)&cd_float[11], 0, 0, 0, FLINEHEIGHT},
    {143, C_TEXT_FONT, -1, (unsigned short)&cd_float[12], 0, 0, 0, FLINEHEIGHT},
    {144, C_TEXT_FONT, -1, (unsigned short)&cd_float[13], 0, 0, 0, FLINEHEIGHT},
    {145, C_TEXT_FONT, -1, (unsigned short)&cd_float[14], 0, 0, 0, FLINEHEIGHT},
    {146, C_TEXT_FONT, -1, (unsigned short)&cd_float[15], 0, 0, 0, FLINEHEIGHT},
    {147, C_TEXT_FONT, -1, (unsigned short)&cd_float[16], 0, 0, 0, FLINEHEIGHT},
    {148, C_TEXT_FONT, -1, (unsigned short)&cd_float[17], 0, 0, 0, FLINEHEIGHT},
    {149, C_TEXT_FONT, -1, (unsigned short)&cd_float[18], 0, 0, 0, FLINEHEIGHT},
    {150, C_TEXT_FONT, -1, (unsigned short)&cd_float[19], 0, 0, 0, FLINEHEIGHT}};

// toolbar controls
_transfer Ctrl ct_area = {0, C_AREA, -1, DEFAULT_FORE, 0, 0, 10000, 10000};
_transfer Ctrl ct_lines[20] =
   {{1, C_TEXT_FONT, -1, (unsigned short)&cdt_lines[0], 0, FLINEHEIGHT*0, 10000, FLINEHEIGHT},
    {2, C_TEXT_FONT, -1, (unsigned short)&cdt_lines[1], 0, FLINEHEIGHT*1, 10000, FLINEHEIGHT},
    {3, C_TEXT_FONT, -1, (unsigned short)&cdt_lines[2], 0, FLINEHEIGHT*2, 10000, FLINEHEIGHT},
    {4, C_TEXT_FONT, -1, (unsigned short)&cdt_lines[3], 0, FLINEHEIGHT*3, 10000, FLINEHEIGHT},
    {5, C_TEXT_FONT, -1, (unsigned short)&cdt_lines[4], 0, FLINEHEIGHT*4, 10000, FLINEHEIGHT},
    {6, C_TEXT_FONT, -1, (unsigned short)&cdt_lines[5], 0, FLINEHEIGHT*5, 10000, FLINEHEIGHT},
    {7, C_TEXT_FONT, -1, (unsigned short)&cdt_lines[6], 0, FLINEHEIGHT*6, 10000, FLINEHEIGHT},
    {8, C_TEXT_FONT, -1, (unsigned short)&cdt_lines[7], 0, FLINEHEIGHT*7, 10000, FLINEHEIGHT},
    {9, C_TEXT_FONT, -1, (unsigned short)&cdt_lines[8], 0, FLINEHEIGHT*8, 10000, FLINEHEIGHT},
    {10, C_TEXT_FONT, -1, (unsigned short)&cdt_lines[9], 0, FLINEHEIGHT*9, 10000, FLINEHEIGHT},
    {11, C_TEXT_FONT, -1, (unsigned short)&cdt_lines[10], 0, FLINEHEIGHT*10, 10000, FLINEHEIGHT},
    {12, C_TEXT_FONT, -1, (unsigned short)&cdt_lines[11], 0, FLINEHEIGHT*11, 10000, FLINEHEIGHT},
    {13, C_TEXT_FONT, -1, (unsigned short)&cdt_lines[12], 0, FLINEHEIGHT*12, 10000, FLINEHEIGHT},
    {14, C_TEXT_FONT, -1, (unsigned short)&cdt_lines[13], 0, FLINEHEIGHT*13, 10000, FLINEHEIGHT},
    {15, C_TEXT_FONT, -1, (unsigned short)&cdt_lines[14], 0, FLINEHEIGHT*14, 10000, FLINEHEIGHT},
    {16, C_TEXT_FONT, -1, (unsigned short)&cdt_lines[15], 0, FLINEHEIGHT*15, 10000, FLINEHEIGHT},
    {17, C_TEXT_FONT, -1, (unsigned short)&cdt_lines[16], 0, FLINEHEIGHT*16, 10000, FLINEHEIGHT},
    {18, C_TEXT_FONT, -1, (unsigned short)&cdt_lines[17], 0, FLINEHEIGHT*17, 10000, FLINEHEIGHT},
    {19, C_TEXT_FONT, -1, (unsigned short)&cdt_lines[18], 0, FLINEHEIGHT*18, 10000, FLINEHEIGHT},
    {20, C_TEXT_FONT, -1, (unsigned short)&cdt_lines[19], 0, FLINEHEIGHT*19, 10000, FLINEHEIGHT}};

// control groups
_transfer Ctrl_Group lctrls = {2, 0, &cl_area, &clr_area};
_transfer Ctrl_Group ctrls = {131, 0, &c_area, 0, 0, 0, 0, {0}, 130};
_transfer Ctrl_Group tctrls = {21, 0, &ct_area};

// window data record
_transfer Window form1 = {
    WIN_NORMAL,
    WIN_CLOSE | WIN_TITLE | WIN_ICON | WIN_MENU | WIN_STATUS | WIN_TOOLBAR | WIN_RESIZABLE | WIN_ADJUSTX | WIN_ADJUSTY,
    0,          // PID
    10, 10,     // x, y
    240, 128,   // w, h
    0, 0,       // xscroll, yscroll
    240, 128,   // wfull, hfull
    100, 64,    // wmin, hmin
    10000, 128*LINEHEIGHT+12, // wmax, hmax
    icon,       // icon
    "Zym",      // title text
    status,     // status text
    &mmenu,     // menu
    &lctrls,    // controls
    &tctrls,    // toolbar
    0};         // toolbar height

// options control data
_transfer char check1 = 1;
_transfer char check2 = 0;
_transfer char check3 = 0;
_transfer char check4 = 0;
_transfer Ctrl_TFrame cdo_tframe1 = {"Default Colors", COLOR_BLACK | AREA_16COLOR, (COLOR_BLACK << 4) | COLOR_LBLUE};
_transfer Ctrl_TFrame cdo_tframe2 = {"Behavior", COLOR_BLACK | AREA_16COLOR, (COLOR_BLACK << 4) | COLOR_LBLUE};
_transfer Ctrl_TFrame cdo_tframe3 = {"Emulation", COLOR_BLACK | AREA_16COLOR, (COLOR_BLACK << 4) | COLOR_LBLUE};
_transfer Ctrl_Text cdo_text1 = {"Foreground:", (COLOR_BLACK << 2) | COLOR_ORANGE, ALIGN_LEFT};
_transfer Ctrl_Text cdo_text2 = {"Background:", (COLOR_BLACK << 2) | COLOR_ORANGE, ALIGN_LEFT};
_transfer Ctrl_Text cdo_text3 = {"Disk caching:", (COLOR_BLACK << 2) | COLOR_ORANGE, ALIGN_LEFT};
_transfer Ctrl_Text cdo_text4 = {"Report interpreter as:", (COLOR_BLACK << 2) | COLOR_ORANGE, ALIGN_LEFT};
_transfer Ctrl_Check cdo_check1 = {&check1, "Score notification (Z3)", (COLOR_BLACK << 2) | COLOR_ORANGE};
_transfer Ctrl_Check cdo_check2 = {&check2, "UNDO support (slower)", (COLOR_BLACK << 2) | COLOR_ORANGE};
_transfer Ctrl_Check cdo_check3 = {&check3, "Tandy bit", (COLOR_BLACK << 2) | COLOR_ORANGE};
_transfer Ctrl_Check cdo_check4 = {&check4, "Pirated", (COLOR_BLACK << 2) | COLOR_ORANGE};

_transfer List_Column cdo_list1_col = {ALIGN_LEFT | LTYPE_TEXT, 0, 80, 0};
_transfer List_Row cdo_list1_rows[11] =
   {{1, "Never"},
    {2, "Auto"},
    {3, ">64 KB"},
    {4, ">128 KB"},
    {5, ">256 KB"},
    {6, ">320 KB"}};
_transfer List cdo_list1 = {6, 0, &cdo_list1_rows[0], 0, 1, 1, &cdo_list1_col, 0, 0};

_transfer List_Column cdo_list2_col = {ALIGN_LEFT | LTYPE_TEXT, 0, 80, 0};
_transfer List_Row cdo_list2_rows[11] =
   {{1, "DECSystem-20"},
    {2, "Apple IIe"},
    {3, "Macintosh"},
    {4, "Amiga"},
    {5, "Atari ST"},
    {6, "IBM PC"},
    {7, "Commodore 128"},
    {8, "Commodore 64"},
    {9, "Apple IIc"},
    {10, "Apple IIgs"},
    {11, "Tandy Color"}};
_transfer List cdo_list2 = {11, 0, &cdo_list2_rows[0], 0, 1, 1, &cdo_list2_col, 0, LIST_SCROLL};

// options controls
_transfer Ctrl co_area = {0, C_AREA, -1, COLOR_ORANGE, 0, 0, 120, 146};
_transfer Ctrl co_tframe1 = {1, C_TFRAME, -1, (unsigned short)&cdo_tframe1, 1, 2, 118, 36};
_transfer Ctrl co_text1 = {2, C_TEXT, -1, (unsigned short)&cdo_text1, 10, 12, 50, 8};
_transfer Ctrl co_frame1 = {3, C_FRAME, -1, (COLOR_BLACK << 12) | (COLOR_BLACK << 8) | AREA_16COLOR | AREA_FILL | DEFAULT_FORE, 64, 11, 47, 9};
_transfer Ctrl co_text2 = {4, C_TEXT, -1, (unsigned short)&cdo_text2, 10, 22, 50, 8};
_transfer Ctrl co_frame2 = {5, C_FRAME, -1, (COLOR_BLACK << 12) | (COLOR_BLACK << 8) | AREA_16COLOR | AREA_FILL | DEFAULT_BACK, 64, 22, 47, 9};
_transfer Ctrl co_tframe2 = {6, C_TFRAME, -1, (unsigned short)&cdo_tframe2, 1, 38, 118, 46};
_transfer Ctrl co_check1 = {7, C_CHECK, -1, (unsigned short)&cdo_check1, 10, 48, 100, 8};
_transfer Ctrl co_check2 = {8, C_CHECK, -1, (unsigned short)&cdo_check2, 10, 58, 100, 8};
_transfer Ctrl co_text3 = {9, C_TEXT, -1, (unsigned short)&cdo_text3, 10, 68, 40, 8};
_transfer Ctrl co_list1 = {10, C_DROPDOWN, -1, (unsigned short)&cdo_list1, 66, 67, 45, 10};
_transfer Ctrl co_tframe3 = {11, C_TFRAME, -1, (unsigned short)&cdo_tframe3, 1, 84, 118, 47};
_transfer Ctrl co_check3 = {12, C_CHECK, -1, (unsigned short)&cdo_check3, 10, 94, 50, 8};
_transfer Ctrl co_check4 = {13, C_CHECK, -1, (unsigned short)&cdo_check4, 66, 94, 50, 8};
_transfer Ctrl co_text4 = {14, C_TEXT, -1, (unsigned short)&cdo_text4, 10, 104, 100, 8};
_transfer Ctrl co_list2 = {15, C_DROPDOWN, -1, (unsigned short)&cdo_list2, 9, 114, 102, 10};
_transfer Ctrl co_button1 = {16, C_BUTTON, -1, (unsigned short)"OK", 4, 131, 54, 12};
_transfer Ctrl co_button2 = {17, C_BUTTON, -1, (unsigned short)"Cancel", 62, 131, 54, 12};

// options control group
_transfer Ctrl_Group octrls = {18, 0, &co_area};

// options window data record
_transfer Window form2 = {
    WIN_NORMAL,
    WIN_CLOSE | WIN_TITLE | WIN_NOTTASKBAR | WIN_MODAL,
    0,          // PID
    10, 10,     // x, y
    120, 146,   // w, h
    0, 0,       // xscroll, yscroll
    120, 146,   // wfull, hfull
    120, 146,   // wmin, hmin
    120, 146,   // wmax, hmax
    0,          // no icon
    "Options",  // title text
    0,          // no status text
    0,          // no menu
    &octrls};   // controls

// app globals
char winID;
char optID;

//==============================================================================
// Memory/file routines
//==============================================================================

signed char gamepid = 0;
unsigned char base_bank = 0;
char* base_addr;
char gamepath[256];
unsigned char gfd = 8; // story file handle
unsigned char tfd = 8; // transcript handle
unsigned char close_gfd = 1;
unsigned char alloc_bank[30];
char* alloc_addr[30];
unsigned char alloc_i = 0;
unsigned short dynlen;
unsigned short dynsecond;
unsigned char undo_bank1;
unsigned char undo_bank2;
char* undo_addr1;
char* undo_addr2;
unsigned char undoable = 0;

void oom(void) {
    MsgBox("Out of memory", 0, 0, COLOR_BLACK, BUTTON_OK, 0, 0, &form1);
}

unsigned char alloc(void) {
    if (Mem_Reserve(0, 0, ALLOC_LEN, &alloc_bank[alloc_i], &alloc_addr[alloc_i]))
        return 1;
    Bank_WriteWord(base_bank, VARS_BASE+5 + 12 + (alloc_i << 2), (unsigned short)alloc_addr[alloc_i]);
    Bank_WriteByte(base_bank, VARS_BASE+5 + 12 + (alloc_i << 2) + 2, alloc_bank[alloc_i]);
    ++alloc_i;
    return 0;
}

void unalloc(void) {
    unalloc_undo();
    while (alloc_i) {
        --alloc_i;
        Mem_Release(alloc_bank[alloc_i], alloc_addr[alloc_i], ALLOC_LEN);
    }
    if (base_bank) {
        Mem_Release(base_bank, base_addr, 0xFBFF);
        base_bank = 0;
    }
    if (gamepid > 0) {
        Proc_Delete(gamepid);
        gamepid = 0;
    }
    if (gfd <= 7)
        File_Close(gfd);
    gfd = 8;
    close_tfd();
}

void copy_from(char* dest, unsigned short src, unsigned short len) {
    unsigned short chunk;
    if (src + len < 0xC000) {
        // entirely below waterline
        Bank_Copy(_symbank, dest, base_bank, GAME_BASE + src, len);
    } else if (src < 0xC000) {
        // crosses waterline
        chunk = 0xC000 - src;
        Bank_Copy(_symbank, dest, base_bank, GAME_BASE + src, chunk);
        Bank_Copy(_symbank, dest, alloc_bank[0], alloc_addr[0], len - chunk);
    } else {
        // entirely above waterline
        Bank_Copy(_symbank, dest, alloc_bank[0], alloc_addr[0] + (src - 0xC000), len);
    }
}

void copy_to(unsigned short dest, char* src, unsigned short len) {
    unsigned short chunk;
    if (dest + len < 0xC000) {
        // entirely below waterline
        Bank_Copy(base_bank, GAME_BASE + dest, _symbank, src, len);
    } else if (dest < 0xC000) {
        // crosses waterline
        chunk = 0xC000 - dest;
        Bank_Copy(base_bank, GAME_BASE + dest, _symbank, src, chunk);
        Bank_Copy(alloc_bank[0], alloc_addr[0], _symbank, src, len - chunk);
    } else {
        // entirely above waterline
        Bank_Copy(alloc_bank[0], alloc_addr[0] + (dest - 0xC000), _symbank, src, len);
    }
}

void copy_globals(void) {
    unsigned char c;
    unsigned short i;
    unsigned short globals = flip_endian(Bank_ReadWord(base_bank, GAME_BASE + 0x0C));
    copy_from(textbuf + 32, globals, 480); // overflows into wrapbuf
    memset(textbuf, 0, 32);
    for (i = 32; i < 512; i += 2) {
        // convert endianness
        c = textbuf[i];
        textbuf[i] = textbuf[i+1];
        textbuf[i+1] = c;
    }
    Bank_Copy(base_bank, GLOBALS, _symbank, textbuf, 512);
}

void oomundo(void) {
    MsgBox("Insufficient memory to enable", "UNDO for this session.", 0, COLOR_BLACK, BUTTON_OK, 0, 0, &form1);
    disable_undo();
}

void unalloc_undo(void) {
    if (undo_bank1) {
        Mem_Release(undo_bank1, undo_addr1, dynlen + (GAME_BASE - BUFFER));
        undo_bank1 = 0;
    }
    if (undo_bank2) {
        Mem_Release(undo_bank2, undo_addr2, dynsecond);
        undo_bank2 = 0;
    }
}

void disable_undo(void) {
    unalloc_undo();
    undo = 0;
    if (base_bank)
        Bank_WriteByte(base_bank, GAME_BASE + 17, Bank_ReadByte(base_bank, GAME_BASE + 17) & ~FLAG_UNDO);
}

//==============================================================================
// Utility functions
//==============================================================================

void quit(void) {
    unalloc();
    exit(0);
}

void close_tfd(void) {
    if (tfd <= 7) {
        File_Write(tfd, _symbank, "\x00\x1A", 2); // AMSDOS EOF
        File_Close(tfd);
    }
    tfd = 8;
}

unsigned short flip_endian(unsigned short val) {
    return (val >> 8) | ((val & 0xFF) << 8);
}

unsigned char rgb2color(unsigned short rgb) {
    // algorithm: high bit of each color group -> 3-bit value
    return (((rgb >> 4) & 1) | ((rgb >> 8) & 2) | ((rgb >> 12) & 4)) + 2;
}

unsigned char widths_regular[] =
   {3, 3, 4, 6, 4, 5, 5, 2, 3, 3, 6, 6, 3, 5, 2, 5,
    5, 5, 5, 5, 5, 5, 5, 5, 5, 5, 3, 3, 4, 5, 4, 5,
    5, 5, 5, 5, 5, 5, 5, 5, 5, 2, 5, 5, 5, 6, 6, 5,
    5, 5, 5, 5, 6, 5, 6, 6, 6, 6, 5, 3, 5, 3, 4, 6,
    3, 5, 5, 5, 5, 5, 3, 5, 5, 2, 3, 5, 3, 6, 5, 5,
    5, 5, 4, 4, 3, 5, 6, 6, 5, 5, 5, 4, 2, 4, 6};
unsigned char charwidth(char ch) {
    if (text_style & STYLE_BOLD)
        return bold[(ch-32)*16+2];
    else if (fixed_bit || (text_style & STYLE_FIXED))
        return 5;
    else
        return widths_regular[ch-32];
}

void default_name(char* extension) {
    char* ptr;
    strcpy(FileBoxPath, gamepath);
    ptr = strrchr(FileBoxPath, '.');
    if (ptr)
        strcpy(ptr, extension);
}

unsigned char select_overwrite(char* mask) {
    unsigned char fd;
    if (FileBox(FileBoxPath, mask, FILEBOX_SAVE | FILEBOX_FILE, ATTRIB_HIDDEN | ATTRIB_VOLUME, 128, 8000, &form1) == FILEBOX_OK) {
        fd = File_Open(_symbank, FileBoxPath);
        if (fd <= 7) {
            File_Close(fd);
            if (MsgBox("Overwrite existing file?", "", "", COLOR_BLACK, BUTTON_YN | TITLE_CONFIRM, 0, 0, &form1) == MSGBOX_YES) {
                Dir_Delete(_symbank, FileBoxPath);
                return 1;
            }
            return 0;
        }
        return 1;
    }
    return 0;
}

void Win_Refresh(void) {
    if (form1.state & WIN_MAXIMIZED)
        Win_Maximize(winID);
    else
        Win_Move(winID, form1.x, form1.y);
}

//==============================================================================
// Interpreter thread
//==============================================================================

_transfer char env[256];
_transfer char gamemsg[14];

char gamebuf[256];
extern void patch(void);
extern unsigned short opparse(void);
extern unsigned short passback1;
extern unsigned short passback2;
extern char* opparse_bank;
extern char* patch_bank;
unsigned short last_toolheight = 0;
unsigned short line_width = LMARGIN;
unsigned short word_width = LMARGIN;
unsigned short refresh_y1 = 0;
unsigned short refresh_y2 = 0;
unsigned char refresh_status[STATUSMAX];
unsigned short refresh_timer = 0;
unsigned char zver;

void do_refresh(char force_refresh) {
    unsigned char i, s1 = STATUSMAX, s2 = 0;
    if (force_refresh || (Sys_Counter16() - refresh_timer) > 50) {
        if (last_toolheight != form1.toolheight) {
            if (outy + TMARGIN + LINEHEIGHT > form1.yscroll + Win_Height(&form1))
                form1.yscroll = outy + TMARGIN + LINEHEIGHT - Win_Height(&form1);
            Win_Refresh();
            last_toolheight = form1.toolheight;
        } else {
            if (refresh_y1 <= refresh_y2) {
                Win_Redraw_Area(winID, -1, 0, 0, refresh_y1 + TMARGIN, 10000, refresh_y2 - refresh_y1);
                if (outy + TMARGIN + LINEHEIGHT > form1.yscroll + Win_Height(&form1)) {
                    Win_ContentY(winID, outy + TMARGIN + LINEHEIGHT - Win_Height(&form1));
                    Idle(); // (hopefully) ensure screen actually refreshes and updates yscroll, for [MORE] calculation
                }
            }
            for (i = 0; i < STATUSMAX; ++i) {
                if (refresh_status[i]) {
                    if (i < s1) s1 = i;
                    if (i > s2) s2 = i;
                }
            }
            if (s1 <= s2)
                Win_Redraw_Toolbar(winID, -(s2-s1+1), s1+1);
        }
        if (ctrls.controls > 131)
            Win_Redraw(winID, 131 - ctrls.controls, 131);
        refresh_y1 = 10000;
        refresh_y2 = 0;
        memset(&refresh_status[0], 0, STATUSMAX);
        refresh_timer = Sys_Counter16();
    }
}

void set_font(void) {
    if (text_style & STYLE_REVERSE)
        text_color = (reg_text_color >> 4) | ((reg_text_color & 0x0F) << 4);
    else
        text_color = reg_text_color;
    *bufptr++ = 2;
    if (fixed_bit || (text_style & STYLE_FIXED))
        *(unsigned short*)bufptr = (unsigned short)&fixed[0];
    else if (text_style & STYLE_BOLD)
        *(unsigned short*)bufptr = (unsigned short)&bold[0];
    else
        *(unsigned short*)bufptr = -1;
    bufptr += 2;
    if (_symversion >= 41) {
        *(unsigned short*)bufptr = (text_style & STYLE_ITALIC) ? 0x0103 : 0x0003;
        bufptr += 2;
    } else if (text_style & STYLE_ITALIC) {
        *bufptr++ = 3;
    } else {
        *bufptr++ = 4;
    }
    *bufptr = 0;
}

void set_color(void) {
    if (bufptr == wrapbuf) {
        // workaround for SymbOS 4.1 behavior: Ctrl_Text_Ctrl can't start with a color code
        *bufptr++ = 3;
        *bufptr++ = 4;
    }
    *bufptr++ = 1;
    *bufptr++ = text_color;
    *bufptr = 0;
}

void clear_status(unsigned char startline) {
    unsigned char i;
    for (i = startline; i < STATUSMAX; ++i) {
        memset(&status_text[i][0], ' ', STATUSMAXLINE);
        status_start[i] = STATUSMAXLINE;
        status_end[i] = 0;
        status_text[i][STATUSMAXLINE] = 0;
        if (i > 0 || zver > 3)
            cdt_lines[i].color = default_color;
    }
}

void clear_window(unsigned char win) {
    unsigned char i;
    if (win == 0) {
        text_style = 0;
        outptr = output + 1;
        bufptr = wrapbuf;
        wordptr = wrapbuf;
        line_width = LMARGIN;
        word_width = LMARGIN;
        *wrapbuf = 0;
        *output = 0;
        *outptr = 0;
        c_area.param = (text_color & 0x0F) | AREA_16COLOR;
        cd_more.color = text_color;
        cd_input.textcolor = text_color;
        cd_input.linecolor = (text_color << 4) | (text_color & 0x0F);
        ctrls.controls = 131;
        outline = Win_Height(&form1) / LINEHEIGHT - 1;
        if (outline > 100)
            outline = 100;
        for (i = 0; i < 128; ++i) {
            cd_lines[i].text = (i < outline) ? output : nullstr;
            cd_lines[i].color = text_color;
        }
        cd_lines[outline].text = outptr;
        outy = c_lines[outline].y - TMARGIN;
        form1.yscroll = 0;
        more_pos = outy;
        if (form1.controls == &ctrls) {
            Win_Redraw(winID, -1, 0);
            Win_Redraw_Slider(winID);
        }
    } else if (win == 1) {
        status_x = 0;
        status_y = 0;
        clear_status(0);
        if (winID)
            Win_Redraw_Toolbar(winID, -1, 0);
    }
}

void update_win_width(void) {
    status_cols = (Win_Width(&form1) + 8) / 5;
    if (status_cols > STATUSMAXLINE)
        status_cols = STATUSMAXLINE;
    Bank_WriteByte(base_bank, GAME_BASE+0x21, status_cols);
    Bank_WriteByte(base_bank, GAME_BASE+0x23, status_cols);
}

void write_cursor(void) {
    Bank_WriteWord(base_bank, VARS_BASE+195, (status_y << 8) | status_x);
}

void split(void) {
    unsigned char i, s, e, id;

    // adjust window
    form1.h += form1.toolheight;
    form1.hmin += form1.toolheight;
    if (form1.yscroll > form1.toolheight)
        form1.yscroll -= form1.toolheight;
    form1.toolheight = status_rows*FLINEHEIGHT + (status_rows ? 1 : 0);
    form1.h -= form1.toolheight;
    form1.hmin -= form1.toolheight;
    form1.yscroll += form1.toolheight;

    // move floating text to the main window
    if (status_seen > status_rows) {
        id = 0;
        for (i = status_rows; i < status_seen+1; ++i) {
            s = status_start[i];
            e = status_end[i];
            if (e > s) {
                cd_float[id].text = &status_text[i][s];
                cd_float[id].color = cdt_lines[i].color;
                c_float[id].x = s*FIXEDWIDTH;
                c_float[id].y = form1.yscroll - form1.toolheight + i*FLINEHEIGHT;
                c_float[id].w = (e - s)*FIXEDWIDTH;
                status_text[i][e] = 0;
                ++id;
            }
        }
        ctrls.controls = 131 + id;
    }

    // clear unseen status
    clear_status(status_seen);
}

void script_on(void) {
    stream2 = 1;
    Bank_WriteByte(base_bank, GAME_BASE+0x11, Bank_ReadByte(base_bank, GAME_BASE+0x11) | 0x01);
    if (tfd == 8) {
        default_name(".txt");
        if (select_overwrite("TXT")) {
            tfd = File_New(_symbank, FileBoxPath, 0);
            if (tfd > 7) {
                File_ErrMsg(&form1);
                stream2 = 0;
                tfd = 8;
            }
        }
    }
}

void script_off(void) {
    stream2 = 0;
    Bank_WriteByte(base_bank, GAME_BASE+0x11, Bank_ReadByte(base_bank, GAME_BASE+0x11) & 0xFE);
}

void flush_script(unsigned char len, unsigned char newline) {
    char* ptrin = wrapbuf;
    char* ptrend = wrapbuf + len;
    char* ptrout = textbuf;

    // only write if transcript file is open
    if (tfd == 8)
        return;

    // output to textbuf, skipping formatting codes
    while (ptrin < ptrend) {
        if (*ptrin == 1)
            ptrin += 2;
        else if (*ptrin == 2)
            ptrin += 3;
        else if (*ptrin == 3)
            ++ptrin;
        else if (*ptrin == 4)
            ++ptrin;
        else
            *ptrout++ = *ptrin++;
    }
    if (newline && ptrout < textbuf + sizeof(textbuf)) {
        *ptrout++ = 13;
        *ptrout++ = 10;
    }
    *ptrout = 0;

    // write to transcript file
    File_Write(tfd, _symbank, textbuf, ptrout - textbuf);
    if (_fileerr == ERR_DISKFULL) {
        MsgBox("Out of disk space for transcript.", 0, 0, COLOR_BLACK, BUTTON_OK, 0, 0, &form1);
        script_off();
    }
}

void flush_buf(char* endptr, unsigned char newline) {
    unsigned short offset;
    unsigned char len = endptr - wrapbuf;
    unsigned char wrapping = endptr < bufptr;
    unsigned char i;

    // out of space: shift output 10 lines up to make room
    while (outline >= 127 || outptr + len > outptrend - 100) {
        offset = cd_lines[10].text - output;
        memcpy(output, cd_lines[10].text, sizeof(output) - offset);
        for (i = 0; i < 118; ++i) {
            cd_lines[i].text = cd_lines[i+10].text;
            if (cd_lines[i].text != nullstr)
                cd_lines[i].text -= offset;
        }
        for (i = 118; i < 128; ++i)
            cd_lines[i].text = nullstr;
        more_pos -= LINEHEIGHT*10;
        outy -= LINEHEIGHT*10;
        outline -= 10;
        outptr -= offset;
        form1.yscroll -= LINEHEIGHT*10;
        if (refresh_y1)
            refresh_y1 -= LINEHEIGHT*10;
        if (refresh_y2)
            refresh_y2 -= LINEHEIGHT*10;
    }

    // output from wrapbuf to endptr
    memcpy(outptr, wrapbuf, len);
    if (stream2)
        flush_script(len, newline);
    outptr += len;
    *outptr = 0;

    // move remainder to start of wrapbuf
    if (wrapping) {
        len = bufptr - endptr;
        memcpy(wrapbuf, endptr, len+1);
        bufptr = wrapbuf + len;
    } else {
        bufptr = wrapbuf;
        wrapbuf[0] = 0;
    }
    wordptr = wrapbuf;

    // update refresh
    if (refresh_y1 > outy)
        refresh_y1 = outy;
    if (refresh_y2 < outy + LINEHEIGHT)
        refresh_y2 = outy + LINEHEIGHT;

    // next line (if requested)
    if (newline) {
        // set up new line
        cd_lines[++outline].text = ++outptr;
        if (wrapping)
            line_width -= word_width;
        else
            line_width = LMARGIN;
        word_width = LMARGIN;
        outy += LINEHEIGHT;

        // add color/font
        // Note that, when wrapping, this sets the *current* font/color, not the
        // font/color before the wrap. This is technically wrong but rarely an issue.
        if (text_style || fixed_bit) {
            *outptr++ = 2;
            if (fixed_bit || (text_style & STYLE_FIXED))
                *(unsigned short*)outptr = (unsigned short)&fixed[0];
            else if (text_style & STYLE_BOLD)
                *(unsigned short*)outptr = (unsigned short)&bold[0];
            outptr += 2;
            if (text_style & STYLE_ITALIC) {
                if (_symversion >= 41) {
                    *(unsigned short*)outptr = 0x0103;
                    outptr += 2;
                } else {
                    *outptr++ = 3;
                }
            }
        }
        if (text_color != default_color) {
            if (_symversion > 40 && !(*(outptr-1))) {
                // workaround for SymbOS 4.1 behavior: Ctrl_Text_Ctrl can't start with a color code
                *(unsigned short*)outptr = 0x0403;
                outptr += 2;
            }
            *outptr++ = 1;
            *outptr++ = text_color;
        }
        *outptr = 0;

        // check for [MORE]
        if (outy - more_pos + LINEHEIGHT > Win_Height(&form1)) {
            do_refresh(1);
            more_pos = outy;
            offset = form1.yscroll + Win_Height(&form1) - LINEHEIGHT;
            cd_more.color = text_color;
            c_more.x = Win_Width(&form1) - c_more.w;
            c_more.y = offset;
            Win_Redraw(winID, 130, 0);
            while (Msg_Receive(gamepid, _sympid, gamemsg) & 1); // clear message queue
            gamemsg[0] = 0;
            while (gamemsg[0] != MSG_KEY)
                Msg_Sleep(gamepid, _sympid, gamemsg);
            c_more.y = 10000;
            Win_Redraw_Area(winID, -1, 0, c_more.x, offset, c_more.w, c_more.h);
        } else {
            do_refresh(0);
        }
    }
}

void print(char* msg) {
    unsigned short win_width = Win_Width(&form1) - RMARGIN;

    // upper window
    if (window) {
        update_win_width();
        if (status_y >= status_rows) {
            if (status_y < STATUSMAX) {
                status_rows = status_y + 1;
                if (status_rows > status_seen)
                    status_seen = status_rows;
                split();
            } else {
                status_y = status_rows-1; // prevent Bad Things if split request could not be fully achieved
            }
        }
        while (*msg) {
            if (status_x > status_cols-1) {
                if (status_y < status_rows-1) {
                    ++status_y;
                    status_x = 0;
                } else {
                    status_x = status_cols-1;
                }
            }
            if (*msg == 13) {
                if (status_y < status_rows-1)
                    ++status_y;
                status_x = 0;
            } else {
                cdt_lines[status_y].color = status_color;
                if (status_y == 0)
                    ct_area.param = status_color & 0x0F;
                status_text[status_y][status_x] = *msg;
                refresh_status[status_y] = 1;
                if (status_x < status_start[status_y])
                    status_start[status_y] = status_x;
                ++status_x;
                if (status_x > status_end[status_y])
                    status_end[status_y] = status_x;
            }
            ++msg;
        }
        write_cursor();
        return;
    }

    // lower window
    while (*msg) {
        if (*msg == 13) {
            flush_buf(bufptr, 1);
        } else {
            *bufptr++ = *msg;
            *bufptr = 0;
            line_width += charwidth(*msg);
            if (*msg == ' ' || *msg == '-') {
                wordptr = bufptr;
                word_width = line_width;
            }
            if (line_width > win_width) {
                if (buffered)
                    flush_buf(wordptr > wrapbuf ? wordptr : bufptr, 1); // can't wrap = break at overflow
                else
                    flush_buf(bufptr, 1);
            }
        }
        ++msg;
    }
}

void resolve_split(void) {
    ctrls.controls = 131;
    if (status_seen > status_rows) {
        status_seen = status_rows;
        split();
    }
}

void do_read(unsigned char mode) {
    unsigned char old_text_style = text_style;
    unsigned char old_fixed_bit = fixed_bit;
    char* ptr;

    // flush and set up input
    flush_buf(bufptr, 0);
    copy_from(input_buf, passback1, sizeof(input_buf));
    if (zver > 4)
        ptr = input_buf + 2 + input_buf[1];
    else
        ptr = input_buf + 1;
    *ptr = 0;
    c_input.x = line_width;
    c_input.y = outy + TMARGIN - 2;
    c_input.w = mode ? 12 : 10000;
    cd_input.text = ptr;
    cd_input.len = 0;
    cd_input.cursor = 0;
    cd_input.scroll = 0;
    cd_input.selection = 0;
    cd_input.maxlen = input_buf[0];
    do_refresh(1);
    more_pos = outy;

    // wait for response
    while (Msg_Receive(gamepid, _sympid, gamemsg) & 1); // clear message queue
    if (mode == 0) {
        // line input
        gamemsg[0] = 0;
        while (1) {
            gamemsg[0] = 0;
            Msg_Sleep(gamepid, _sympid, gamemsg);
            if (gamemsg[0] == MSG_KEY && gamemsg[1] == KEY_ENTER)
                break;
            if (gamemsg[0] == MSG_SAVE) {
                strcpy(ptr, "save");
                break;
            }
            if (gamemsg[0] == MSG_RESTORE) {
                strcpy(ptr, "restore");
                break;
            }
        }

        // format command as output
        c_input.y = 10000;
        ctrls.controls = 131;   // remove float
        print(" ");
        text_style = STYLE_BOLD;
        fixed_bit = 0;
        set_font();
        print(ptr);
        text_style = old_text_style;
        fixed_bit = old_fixed_bit;
        set_font();
        strcpy(status, "Working...");
        Win_Redraw_Status(winID);
        flush_buf(bufptr, 1);
        do_refresh(1);

        // format return textbuf (as lowercase)
        if (zver > 4)
            input_buf[1] += cd_input.len;
        while (*ptr) {
            if (*ptr >= 'A' && *ptr <= 'Z')
                *ptr += 32;
            ++ptr;
        }
        copy_to(passback1, input_buf, input_buf[0]+2);

    } else {
        // keypress
        gamemsg[0] = 0;
        while (gamemsg[0] != MSG_KEY)
            Msg_Sleep(gamepid, _sympid, gamemsg);

        // load keypress into BUFFER
        c_input.y = 10000;
        Bank_WriteWord(base_bank, BUFFER, gamemsg[1]);
    }

    // reset split and [more] position
    resolve_split();
    more_pos = outy;
}

void game_quit(void) {
    flush_buf(bufptr, 1);
    do_refresh(1);
    strcpy(status, "Story finished");
    Win_Redraw_Status(winID);
    while (1)
        Msg_Sleep(gamepid, -1, gamemsg);
}

unsigned char save_game(void) {
    unsigned char fd;
    default_name(".sav");
    if (select_overwrite("SAV")) {
        fd = File_New(_symbank, FileBoxPath, 0);
        if (fd <= 7) {
            File_Write(fd, base_bank, BUFFER, dynlen + (GAME_BASE - BUFFER));
            if (dynsecond)
                File_Write(fd, alloc_bank[1], alloc_addr[1], dynsecond);
            File_Close(fd);
            return 1;
        } else {
            File_ErrMsg(&form1);
            return 0;
        }
    }
    return 0;
}

unsigned char restore_game(void) {
    unsigned char fd;
    default_name(".sav");
    if (FileBox(FileBoxPath, "SAV", FILEBOX_OPEN | FILEBOX_FILE, ATTRIB_HIDDEN | ATTRIB_VOLUME, 128, 8000, &form1) == FILEBOX_OK) {
        fd = File_Open(_symbank, FileBoxPath);
        if (fd <= 7) {
            File_Read(fd, base_bank, BUFFER, dynlen + (GAME_BASE - BUFFER));
            if (dynsecond)
                File_Read(fd, alloc_bank[1], alloc_addr[1], dynsecond);
            File_Close(fd);
            return 2;
        } else {
            File_ErrMsg(&form1);
            return 0;
        }
    }
    return 0;
}

void gamethread(void) {
    unsigned short result;
    unsigned char c, flags2, old_fixed_bit;
    char* ptr;

game_start:
    Bank_WriteByte(base_bank, VARS_BASE+4, gamepid);
    strcpy(status, "Working...");
    Win_Redraw_Status(winID);
    while (1) {
        result = opparse();
        switch (result & 0xFF) {
        case RPRINT:
            old_fixed_bit = fixed_bit;
            flags2 = Bank_ReadByte(base_bank, GAME_BASE+0x11);
            fixed_bit = flags2 & 2;
            script_bit = flags2 & 1;
            if (fixed_bit != old_fixed_bit)
                set_font();
            if (script_bit && !stream2)
                script_on();
            else if (!script_bit && stream2)
                script_off();
            Bank_Copy(_symbank, gamebuf, base_bank, BUFFER, sizeof(gamebuf));
            print(gamebuf);
            break;
        case RREAD:
            strcpy(status, "Ready");
            Win_Redraw_Status(winID);
            do_read(0);
            break;
        case RINPUT:
            strcpy(status, "Ready");
            Win_Redraw_Status(winID);
            do_read(1);
            break;
        case RSPLIT:
            status_rows = passback1 > STATUSMAX ? STATUSMAX : passback1;
            if (zver == 3) {
                ++status_rows;
                clear_window(1);
            }
            if (status_rows > status_seen)
                status_seen = status_rows;
            split();
            break;
        case RSTATUS:
            Bank_Copy(_symbank, &status_text[0][0], base_bank, BUFFER, STATUSMAXLINE);
            refresh_status[0] = 1;
            break;
        case RCLEAR:
            if (passback1 == -1) {
                status_rows = 0;
                split();
                clear_window(0);
            } else if (passback1 == -2) {
                clear_window(0);
                clear_window(1);
            } else {
                clear_window(passback1);
            }
            resolve_split();
            break;
        case RSCREEN:
            window = passback1;
            if (window) {
                status_x = 0;
                status_y = (zver == 3) ? 1 : 0;
            }
            break;
        case RERASE:
            if (window) {
                memset(&status_text[status_y][status_x], ' ', STATUSMAXLINE - status_x);
                refresh_status[status_y] = 1;
                do_refresh(1);
            }
            break;
        case RCURSET:
            if (window) {
                update_win_width();
                status_x = passback2 - 1;
                status_y = passback1 - 1;
                write_cursor();
            }
            break;
        case RSCORE:
            flush_buf(bufptr, 0);
            if ((int)passback1 > 0) { // passed back as negated difference, for Reasons
                strcpy(textbuf, "[Your score has gone down by ");
            } else {
                strcpy(textbuf, "[Your score has gone up by ");
                passback1 = abs((int)passback1);
            }
            itoa(passback1, textbuf + strlen(textbuf), 10);
            if (passback1 > 1)
                strcat(textbuf, passback1 > 1 ? " points.]\r\r" : " point.]\r\r");
            // insert notification before prompt line
            *(++outptr) = 0;
            ptr = cd_lines[outline].text;
            cd_lines[outline].text = outptr;
            line_width = 0;
            print(textbuf);
            print(ptr);
            break;
        case RHLIGHT:
            if (window) {
                if ((result >> 8) & STYLE_REVERSE)
                    status_color = default_reverse;
                else
                    status_color = default_color;
            } else {
                text_style = result >> 8;
                set_font();
                if (text_color != DEFAULT_COLOR)
                    set_color();
            }
            break;
        case RTCOLOR:
            passback1 = rgb2color(passback1);
            passback2 = rgb2color(passback2);
            // FALL THROUGH
        case RCOLOR:
            if (!window) {
                if (passback1 == 0)
                    passback1 = (text_color >> 4);
                else if (passback1 == 1)
                    passback1 = default_fore;
                else
                    passback1 = color_map[screenmode][passback1];
                if (passback2 == 0)
                    passback2 = (text_color & 0x0F);
                else if (passback2 == 1)
                    passback2 = default_back;
                else
                    passback2 = color_map[screenmode][passback2];
                reg_text_color = (passback1 << 4) | passback2;
                if (text_style & STYLE_REVERSE)
                    text_color = (passback2 << 4) | passback1;
                else
                    text_color = reg_text_color;
                set_color();
            }
            break;
        case RSTREAM:
            if (passback1 == 2)
                script_on();
            else if (passback1 == -2)
                script_off();
            break;
        case RBUFOUT:
            buffered = passback1;
            break;
        case RSAVE:
            passback1 = save_game();
            break;
        case RRESTORE:
            passback1 = restore_game();
            break;
        case RISAVE:
            if (undo) {
                Bank_Copy(undo_bank1, undo_addr1, base_bank, BUFFER, dynlen + (GAME_BASE - BUFFER));
                if (dynsecond)
                    Bank_Copy(undo_bank2, undo_addr2, alloc_bank[1], alloc_addr[1], dynsecond);
                undoable = 1;
                passback1 = 1;
            } else {
                passback1 = -1;
            }
            break;
        case RIRESTORE:
            if (undo) {
                if (undoable) {
                    Bank_Copy(base_bank, BUFFER, undo_bank1, undo_addr1, dynlen + (GAME_BASE - BUFFER));
                    if (dynsecond)
                        Bank_Copy(alloc_bank[1], alloc_addr[1], undo_bank2, undo_addr2, dynsecond);
                    passback1 = 2;
                } else {
                    passback1 = 0;
                }
            } else {
                passback1 = -1;
            }
            break;
        case RRESTART:
            script_off();
            close_tfd();
            if (load_game(1))
                game_quit();
            goto game_start;
        case ROVERFLOW:
            // This is the only Z-machine error we check for, because it is the
            // only fatal error likely to occur in published story files.
            print("[Stack overflow: out of memory]\r");
            // fall through
        case RQUIT:
            game_quit();
            break;
        }
    }
}

//==============================================================================
// Main interface
//==============================================================================

void status_percent(unsigned char val) {
    strcpy(status, "Loading story file...");
    if (val) {
        strcat(status, " (");
        itoa(val, status + 23, 10);
        strcat(status, "%)");
    }
    Win_Redraw_Status(winID);
}

unsigned char load_game(unsigned char restart) {
    unsigned char fd;
    unsigned short pc;
    unsigned long flen;
    unsigned long fdone;

    // restart everything
    if (!restart) {
        unalloc();
        close_gfd = 1;
    }
    stream2 = 0;
    text_color = default_color;
    reg_text_color = text_color;
    window = 0;
    clear_window(0);
    clear_window(1);
    status_rows = 0;
    status_seen = 0;
    split();
    Win_Refresh();

    // reserve initial memory
    if (!base_bank) {
        if (Mem_Reserve(0, 0, 0xFB00, &base_bank, &base_addr)) {
            oom();
            unalloc();
            return 1;
        }
    }

    // load interpreter
    strcpy(status, "Loading interpreter core...");
    Win_Redraw_Status(winID);
    Dir_PathAdd(0, "INTERP.BIN", textbuf);
    fd = File_Open(_symbank, textbuf);
    if (fd <= 7) {
        if (restart)
            Bank_Copy(_symbank, textbuf, base_bank, VARS_BASE+5, 128); // save page banks
        File_Seek(fd, 0x400, SEEK_SET);
        File_Read(fd, base_bank, TERP_BASE, 0x4000);
        File_Close(fd);
        if (restart)
            Bank_Copy(base_bank, VARS_BASE+5, _symbank, textbuf, 128); // restore page banks
    } else {
        File_ErrMsg(&form1);
        MsgBox("Cannot load INTERP.BIN", 0, 0, COLOR_BLACK, BUTTON_OK, 0, 0, 0);
        unalloc();
        return 1;
    }

    // status
    status_percent(0);

    // load story file
    if (gfd == 8)
        gfd = File_Open(_symbank, gamepath);
    if (gfd <= 7) {
        if (restart) {
            File_Seek(gfd, 0, SEEK_SET);
            File_Read(gfd, base_bank, GAME_BASE, 0xC000);
            if (dynsecond)
                File_Read(gfd, alloc_bank[1], alloc_addr[1], ALLOC_LEN);
        } else {
            flen = File_Seek(gfd, 0, SEEK_END);
            File_Seek(gfd, 0, SEEK_SET);
            File_Read(gfd, base_bank, GAME_BASE, 0xC000);
            fdone = 0xC000;
            if (flen > cache_line[caching]) {
                flen = cache_line[caching];
                close_gfd = 0;
            } else {
                close_gfd = 1;
            }
            while (fdone < flen) {
                status_percent(fdone * 100 / flen);
                if (alloc()) {
                    if (caching == 1 && fdone > 0xC000) {
                        close_gfd = 0;
                        break;
                    } else {
                        oom();
                        unalloc();
                        return 1;
                    }
                }
                File_Read(gfd, alloc_bank[alloc_i-1], alloc_addr[alloc_i-1], ALLOC_LEN);
                fdone += ALLOC_LEN;
            }
        }
        if (close_gfd) {
            File_Close(gfd);
            gfd = 8;
        }
    } else {
        File_ErrMsg(&form1);
        unalloc();
        return 1;
    }
    zver = Bank_ReadByte(base_bank, GAME_BASE);
    pc = flip_endian(Bank_ReadWord(base_bank, GAME_BASE+6));
    Bank_WriteByte(base_bank, VARS_BASE, score_notify | (pirated << 1));
    Bank_WriteByte(base_bank, VARS_BASE+1, base_bank);
    Bank_WriteByte(base_bank, VARS_BASE+3, gfd);
    Bank_WriteWord(base_bank, VARS_BASE+185, pc + (unsigned short)GAME_BASE);
    Bank_WriteWord(base_bank, VARS_BASE+187, pc);
    *opparse_bank = base_bank;
    *patch_bank = base_bank;

    // flags/info
    if (zver == 3 && tandy)
        Bank_WriteByte(base_bank, GAME_BASE+1, Bank_ReadByte(base_bank, GAME_BASE+1) | 8); // Tandy bit
    Bank_WriteByte(base_bank, GAME_BASE+0x1E, terpid); // terp number
    Bank_WriteByte(base_bank, GAME_BASE+0x20, STATUSMAX); // screen height
    Bank_WriteByte(base_bank, GAME_BASE+0x25, STATUSMAX); // screen height in units
    update_win_width();
    if (!undo)
        disable_undo();

    // measure dynamic memory
    if (!restart) {
        dynsecond = 0;
        dynlen = flip_endian(Bank_ReadWord(base_bank, GAME_BASE + 14));
        if (dynlen > 0xC000) {
            dynsecond = dynlen - 0xC000;
            dynlen = 0xC000;
        }

        // allocate undo buffer
        if (undo) {
            if (Mem_Reserve(0, 0, dynlen, &undo_bank1, &undo_addr1)) {
                oomundo();
            } else if (dynsecond) {
                if (Mem_Reserve(0, 0, dynsecond, &undo_bank2, &undo_addr2))
                    oomundo();
            }
        }
    }

    // v3 status line
    if (zver == 3) {
        status_rows = 1;
        status_seen = 1;
        cdt_lines[0].color = default_reverse;
        ct_area.param = default_fore;
        split();
    }

    // refresh screen
    form1.controls = &ctrls;
    form1.flags &= ~WIN_ADJUSTY;
    form1.hfull = 128*LINEHEIGHT+12;
    do_refresh(1);
    Win_Refresh();

    // start terp
    patch();
    copy_globals();
    if (!restart) {
        gamepid = thread_start(gamethread, env, sizeof(env));
        if (gamepid == -1) {
            MsgBox("Failed to launch interpreter process.", 0, 0, COLOR_BLACK, BUTTON_OK, 0, 0, 0);
            unalloc();
            gamepid = 0;
            return 1;
        }
    }

	// success!
	return 0;
}

void options(void) {
    unsigned char fd;
    int i;

    // open window
    co_frame1.param = (COLOR_BLACK << 12) | (COLOR_BLACK << 8) | AREA_16COLOR | AREA_FILL | default_fore;
    co_frame2.param = (COLOR_BLACK << 12) | (COLOR_BLACK << 8) | AREA_16COLOR | AREA_FILL | default_back;
    check1 = score_notify;
    check2 = undo;
    check3 = tandy;
    check4 = pirated;
    cdo_list1.clicked = caching;
    cdo_list2.clicked = terpid - 1;
    optID = Win_Open(_symbank, &form2);
    form1.modal = optID + 1;

    // event loop
	while (1) {
		_symmsg[0] = 0;
		Msg_Sleep(_sympid, -1, _symmsg);
		if (_symmsg[0] == MSR_DSK_WCLICK) {
            // user interaction
			switch (_symmsg[2]) {
            case DSK_ACT_CLOSE: // Alt+F4 or click close
                goto optdone;

            case DSK_ACT_CONTENT: // content click
                switch (_symmsg[8]) {
                case 3: // foreground color
                    i = color_picker(co_frame1.param & 0x0F);
                    if (i != -1) {
                        co_frame1.param = (co_frame1.param & 0xFFF0) | i;
                        Win_Redraw(optID, 3, 0);
                    }
                    break;
                case 5: // background color
                    i = color_picker(co_frame2.param & 0x0F);
                    if (i != -1) {
                        co_frame2.param = (co_frame2.param & 0xFFF0) | i;
                        Win_Redraw(optID, 5, 0);
                    }
                    break;
                case 16: // OK
                    if (gamepid > 0)
                        MsgBox("Changes will take full effect", "after restarting the game.", 0, COLOR_BLACK, BUTTON_OK | TITLE_INFO, 0, 0, &form2);
                    default_fore = co_frame1.param & 0x0F;
                    default_back = co_frame2.param & 0x0F;
                    default_color = (default_fore << 4) | default_back;
                    default_reverse = (default_back << 4) | default_fore;
                    score_notify = check1;
                    undo = check2;
                    tandy = check3;
                    pirated = check4;
                    caching = cdo_list1.clicked;
                    terpid = cdo_list2.clicked + 1;
                    Dir_PathAdd(0, "ZYM.INI", textbuf);
                    fd = File_New(_symbank, textbuf, 0);
                    if (fd <= 7) {
                        textbuf[0] = default_fore;
                        textbuf[1] = default_back;
                        textbuf[2] = score_notify;
                        textbuf[3] = undo;
                        textbuf[4] = tandy;
                        textbuf[5] = pirated;
                        textbuf[6] = caching;
                        textbuf[7] = terpid;
                        File_Write(fd, _symbank, textbuf, 8);
                        File_Close(fd);
                    }
                    goto optdone;
                case 17: // Cancel
                    goto optdone;
                }
			}
		}
	}

optdone:
    form1.modal = 0;
    Win_Close(optID);
}

int main(int argc, char *argv[]) {
    unsigned char fd;

    // initial setup
    screenmode = (Screen_Colors() == 16) ? 1 : 0;
    Dir_PathAdd(0, "ZYM.INI", textbuf);
    fd = File_Open(_symbank, textbuf);
    if (fd <= 7) {
        File_Read(fd, _symbank, textbuf, 8);
        default_fore = textbuf[0];
        default_back = textbuf[1];
        default_color = (default_fore << 4) | default_back;
        default_reverse = (default_back << 4) | default_fore;
        score_notify = textbuf[2];
        undo = textbuf[3];
        tandy = textbuf[4];
        pirated = textbuf[5];
        caching = textbuf[6];
        terpid = textbuf[7];
        File_Close(fd);
    }

    // open window
    *(unsigned short*)&output[5] = (unsigned short)(output + 12); // link graphics header
    *(unsigned short*)&output[7] = (unsigned short)(output + 11);
    form1.x = (Screen_Width() >> 1) - (form1.w >> 1) - 6;
    form1.y = (Screen_Height() >> 1) - (form1.h >> 1) - 24;
    form2.x = (Screen_Width() >> 1) - (form2.w >> 1);
    form2.y = (Screen_Height() >> 1) - (form2.h >> 1) - 10;
    if ((int)form1.y < 0) form1.y = 0;
    if ((int)form2.y < 0) form2.y = 0;
	winID = Win_Open(_symbank, &form1);

	// load game
	if (argv[1][0]) {
        strcpy(gamepath, argv[1]);
        load_game(0);
	} else {
        Dir_PathAdd(0, "\\*", gamepath);
	}

    // event loop
	while (1) {
		_symmsg[0] = 0;
		Msg_Sleep(_sympid, -1, _symmsg);
		if (_symmsg[0] == MSR_DSK_WCLICK) {
            // user interaction
			switch (_symmsg[2]) {
            case DSK_ACT_KEY: // keypress
                if (gamepid > 0 && _symmsg[4] < 152 && keys[_symmsg[4]]) {
                    _symmsg[0] = MSG_KEY;
                    _symmsg[1] = keys[_symmsg[4]];
                    Msg_Send(_sympid, gamepid, _symmsg);
                }
                break;

            case DSK_ACT_CLOSE: // Alt+F4 or click close
                quit();

            case DSK_ACT_MENU: // menu option
                switch (_symmsg[8]) {
                case 11: // load
                    if (FileBox(gamepath, "Z* ", FILEBOX_OPEN | FILEBOX_FILE, ATTRIB_HIDDEN | ATTRIB_VOLUME, 128, 8000, &form1) == FILEBOX_OK) {
                        strcpy(gamepath, FileBoxPath);
                        load_game(0);
                    }
                    break;
                case 13: // save
                    if (gamepid > 0) {
                        _symmsg[0] = MSG_SAVE;
                        Msg_Send(_sympid, gamepid, _symmsg);
                    }
                    break;
                case 14: // restore
                    if (gamepid > 0) {
                        _symmsg[0] = MSG_RESTORE;
                        Msg_Send(_sympid, gamepid, _symmsg);
                    }
                    break;
                case 15: // transcript
                    if (gamepid > 0)
                        script_on();
                    break;
                case 17: // exit
                    quit();
                case 21: // options
                    options();
                    break;
                case 31: // index
                    Dir_PathAdd(0, "ZYM.HLP", textbuf);
                    App_Run(_symbank, textbuf, 0);
                    break;
                case 33: // about
                    MsgBox("Zym II v1.0",
                           "Z-Machine Interpreter",
                           "(C) 2026 Daniel E. Gaskell",
                           COLOR_BLACK, BUTTON_OK | TITLE_INFO | MSGBOX_ICON,
                           _symicon4, _symicon16,
                           &form1);
                    break;
                }
                break;
			}

		} else if (_symmsg[0] == MSR_DSK_CFOCUS) {
		    // focus changed
		    ctrls.focusctrl = 130; // force focus to stay on input
		}
	}
}
