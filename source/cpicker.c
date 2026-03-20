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

_transfer char* colornames[16] =
    {"Yellow",
     "Black",
     "Orange",
     "Red",
     "Cyan",
     "Dark Blue",
     "Light Blue",
     "Blue",
     "White",
     "Green",
     "Light Green",
     "Magenta",
     "Light Yellow",
     "Gray",
     "Pink",
     "Light Red"};

_transfer Ctrl_Text cp_preview = {"Black", (COLOR_BLACK << 2) | COLOR_ORANGE, ALIGN_LEFT};
_transfer Ctrl cp_area =   {18, C_AREA,   -1, COLOR_ORANGE, 0, 0, 10000, 10000};
_transfer Ctrl cp_ptext =  {19, C_TEXT,   -1, (unsigned short)&cp_preview, 3, 2, 80, 8};
_transfer Ctrl cp_col0 =   {0, C_FRAME,   -1, (COLOR_BLACK << 12) | (COLOR_BLACK << 8) | 0 | AREA_16COLOR | AREA_FILL,    2, 12, 12, 12};
_transfer Ctrl cp_col1 =   {1, C_FRAME,   -1, (COLOR_BLACK << 12) | (COLOR_BLACK << 8) | 1 | AREA_16COLOR | AREA_FILL,   16, 12, 12, 12};
_transfer Ctrl cp_col2 =   {2, C_FRAME,   -1, (COLOR_BLACK << 12) | (COLOR_BLACK << 8) | 2 | AREA_16COLOR | AREA_FILL,   30, 12, 12, 12};
_transfer Ctrl cp_col3 =   {3, C_FRAME,   -1, (COLOR_BLACK << 12) | (COLOR_BLACK << 8) | 3 | AREA_16COLOR | AREA_FILL,   44, 12, 12, 12};
_transfer Ctrl cp_col4 =   {4, C_FRAME,   -1, (COLOR_BLACK << 12) | (COLOR_BLACK << 8) | 4 | AREA_16COLOR | AREA_FILL,   58, 12, 12, 12};
_transfer Ctrl cp_col5 =   {5, C_FRAME,   -1, (COLOR_BLACK << 12) | (COLOR_BLACK << 8) | 5 | AREA_16COLOR | AREA_FILL,   72, 12, 12, 12};
_transfer Ctrl cp_col6 =   {6, C_FRAME,   -1, (COLOR_BLACK << 12) | (COLOR_BLACK << 8) | 6 | AREA_16COLOR | AREA_FILL,   86, 12, 12, 12};
_transfer Ctrl cp_col7 =   {7, C_FRAME,   -1, (COLOR_BLACK << 12) | (COLOR_BLACK << 8) | 7 | AREA_16COLOR | AREA_FILL,  100, 12, 12, 12};
_transfer Ctrl cp_col8 =   {8, C_FRAME,   -1, (COLOR_BLACK << 12) | (COLOR_BLACK << 8) | 8 | AREA_16COLOR | AREA_FILL,    2, 26, 12, 12};
_transfer Ctrl cp_col9 =   {9, C_FRAME,   -1, (COLOR_BLACK << 12) | (COLOR_BLACK << 8) | 9 | AREA_16COLOR | AREA_FILL,   16, 26, 12, 12};
_transfer Ctrl cp_col10 =  {10, C_FRAME,  -1, (COLOR_BLACK << 12) | (COLOR_BLACK << 8) | 10 | AREA_16COLOR | AREA_FILL,  30, 26, 12, 12};
_transfer Ctrl cp_col11 =  {11, C_FRAME,  -1, (COLOR_BLACK << 12) | (COLOR_BLACK << 8) | 11 | AREA_16COLOR | AREA_FILL,  44, 26, 12, 12};
_transfer Ctrl cp_col12 =  {12, C_FRAME,  -1, (COLOR_BLACK << 12) | (COLOR_BLACK << 8) | 12 | AREA_16COLOR | AREA_FILL,  58, 26, 12, 12};
_transfer Ctrl cp_col13 =  {13, C_FRAME,  -1, (COLOR_BLACK << 12) | (COLOR_BLACK << 8) | 13 | AREA_16COLOR | AREA_FILL,  72, 26, 12, 12};
_transfer Ctrl cp_col14 =  {14, C_FRAME,  -1, (COLOR_BLACK << 12) | (COLOR_BLACK << 8) | 14 | AREA_16COLOR | AREA_FILL,  86, 26, 12, 12};
_transfer Ctrl cp_col15 =  {15, C_FRAME,  -1, (COLOR_BLACK << 12) | (COLOR_BLACK << 8) | 15 | AREA_16COLOR | AREA_FILL, 100, 26, 12, 12};
_transfer Ctrl cp_ok =     {16, C_BUTTON, -1, (unsigned short)"OK", 30, 40, 40, 12};
_transfer Ctrl cp_cancel = {17, C_BUTTON, -1, (unsigned short)"Cancel", 72, 40, 40, 12};
_transfer Ctrl_Group cp_ctrls = {20, 0, &cp_area};

_transfer Window cp_form = {
    WIN_NORMAL,
    WIN_CLOSE | WIN_NOTTASKBAR | WIN_TITLE | WIN_MODAL,
    0,          // PID
    20, 20,     // x, y
    114, 54,    // w, h
    0, 0,       // xscroll, yscroll
    114, 54,    // wfull, hfull
    114, 54,    // wmin, hmin
    114, 54,    // wmax, hmax
    0,          // no icon
    "Picker",   // title text
    0,          // no status text
    0,          // no menu
    &cp_ctrls}; // controls

int color_picker(unsigned char start_color, Window* modalWin) {
    unsigned char cpid, cid;
    unsigned char picked_color = start_color;

    // open form
    cp_preview.text = colornames[start_color];
    cp_form.x = (Screen_Width() / 2) - 57;
    cp_form.y = (Screen_Height() / 2) - 32;
    cpid = Win_Open(_symbank, &cp_form);
    modalWin->modal = cpid + 1;

    // handle events
    while (1) {
		_symmsg[0] = 0;
		Msg_Sleep(_sympid, -1, _symmsg);
		if (_symmsg[0] == MSR_DSK_WCLICK && _symmsg[1] == cpid) {
			cid = _symmsg[8];
            switch (_symmsg[2]) {
				case DSK_ACT_CLOSE: // Alt+F4 or click close
                    modalWin->modal = 0;
                    Win_Close(cpid);
				    return -1;
                case DSK_ACT_CONTENT: // clicked control
                    if (cid < 16) {
                        picked_color = cid;
                        cp_preview.text = colornames[cid];
                        Win_Redraw_Area(cpid, -1, 0, 0, 2, 114, 8);
                    } else if (cid == 16) {
                        modalWin->modal = 0;
                        Win_Close(cpid);
                        return picked_color;
                    } else if (cid == 17) {
                        modalWin->modal = 0;
                        Win_Close(cpid);
                        return -1;
                    }
                    break;
			}
		}
	}
}
