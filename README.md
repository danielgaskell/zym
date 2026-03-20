# Zym II

Zym II is a Z-machine interpreter for [SymbOS](http://symbos.org). It requires SymbOS 4.0 or greater.

<img src="https://github.com/danielgaskell/zym/blob/main/screenshots/cpc_curses.png" alt="Curses" width="426" height="266"> <img src="https://github.com/danielgaskell/zym/blob/main/screenshots/msx_photopia.png" alt="Photopia" width="322" height="266">

## Features

* Supports Z-code versions 3, 4, 5, and 8
* New optimized core in Z80 assembly
* Proportional fonts
* Colored text
* Scrollback
* UNDO support
* Transcripting
* No limits on story file size or dynamic memory
* Run from RAM or partially from disk, for systems with limited RAM

## Inform 6 acceleration

To improve the performance of modern games on 8-bit hardware, Zym II includes a tool (`tools/accel.py`) for patching `.z5` and `.z8` story files with custom opcodes that speed up the slowest Inform 6 library routines. Games in the `games` directory are pre-patched and will only run on Zym II.

Acceleration improves the performance of a typical Inform 6 game by 30-60%. (The biggest gain comes from inlining `OC__Cl`, which implements the Inform 6 `ofclass` operator and accounts for 40% of all opcodes executed in many Inform 6 games.)

## License

Zym II is distributed under the MIT License.
