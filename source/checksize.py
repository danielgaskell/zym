# Copyright 2026 Daniel E. Gaskell
#
# Permission is hereby granted, free of charge, to any person obtaining a copy of
# this software and associated documentation files (the "Software"), to deal in
# the Software without restriction, including without limitation the rights to
# use, copy, modify, merge, publish, distribute, sublicense, and/or sell copies
# of the Software, and to permit persons to whom the Software is furnished to do
# so, subject to the following conditions:
# 
# The above copyright notice and this permission notice shall be included in all
# copies or substantial portions of the Software.
# 
# THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR
# IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF MERCHANTABILITY, FITNESS
# FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT. IN NO EVENT SHALL THE AUTHORS OR
# COPYRIGHT HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER LIABILITY, WHETHER
# IN AN ACTION OF CONTRACT, TORT OR OTHERWISE, ARISING FROM, OUT OF OR IN
# CONNECTION WITH THE SOFTWARE OR THE USE OR OTHER DEALINGS IN THE SOFTWARE.

from pathlib import Path

path = Path("interp.bin")
data = path.read_bytes()

# free bytes in terp
file_size = len(data)
low_size = int.from_bytes(data[0x040F:0x0411], "little")

# free bytes in patch
zero_count = 0
for i in range(0x2300 - 1, -1, -1):
    if data[i] == 0:
        zero_count += 1
    else:
        break
free_bytes = 0x2000 - low_size

print(f"Core size: 0x{file_size:04X} (bytes free: {free_bytes} in terp, {zero_count} in patch)")

if free_bytes < 0:
    print("WARNING: terp oversized!")
    