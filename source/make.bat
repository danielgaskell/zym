@echo off
..\scc\bin\as zmachine.s
..\scc\bin\ld -b -o interp.bin zmachine.o
python checksize.py
echo Compiling exe...
..\scc\bin\cc zym.c hooks.s cpicker.c -h 0 -N "Zym" -G icon4.sgx -g icon16.sgx
