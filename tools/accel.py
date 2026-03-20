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

import argparse
import re
import shutil
import subprocess
import sys
import tempfile
from pathlib import Path
from collections import defaultdict

# ----------------------------------------------------------------------
# routine patterns: name -> (pattern_lines, replacement_bytes)
# ----------------------------------------------------------------------

ROUTINE_PATTERNS = {
    "OC__Cl": (
        [
            "?????:  42 01 01 cc             JL              L00,#01 [TRUE] ?????",
            "?????:  d5 1f ?? ?? ff 00       SUB             #????,#ff -> -(SP)",
            "?????:  63 01 00 57             JG              L00,(SP)+ [FALSE] ?????",
            "?????:  c1 97 02 03 04 40       JE              L01,#03,#04 [FALSE] RFALSE",
            "?????:  55 02 01 00             SUB             L01,#01 -> -(SP)",
            "?????:  d9 2f ?? ?? 01 00       CALL_2S         ????? (L00) -> -(SP)",
            "?????:  61 00 00 c1             JE              (SP)+,(SP)+ [TRUE] RTRUE",
            "?????:  b1                      RFALSE          ",
            # ...routine continues, with slight library variations...
        ],
        b"",
    ),
    "RA__Pr (short form)": (
        [
            "?????:  42 02 40 4b             JL              L01,#40 [FALSE] ?????",
            "?????:  43 02 00 47             JG              L01,#00 [FALSE] ?????",
            "?????:  72 01 02 00             GET_PROP_ADDR   L00,L01 -> -(SP)",
            "?????:  b8                      RET_POPPED      ",
            "?????:  c9 8f 02 80 00 00       AND             L01,#8000 -> -(SP)",
            "?????:  a0 00 80 47             JZ              (SP)+ [TRUE] ?????",
            "?????:  49 02 ff 00             AND             L01,#ff -> -(SP)",
            "?????:  cf 2f ?? ?? 00 05       LOADW           #????,(SP)+ -> L04",
            "?????:  52 05 03 00             GET_PROP_ADDR   L04,#03 -> -(SP)",
            # ...routine continues...
        ],
        b"",
    ),
    "RA__Pr (long form)": (
        [
            "?????:  a0 01 c0                JZ              L00 [TRUE] RFALSE",
            "?????:  42 02 40 4e             JL              L01,#40 [FALSE] ?????",
            "?????:  43 02 00 4a             JG              L01,#00 [FALSE] ?????",
            "?????:  72 01 02 ff             GET_PROP_ADDR   L00,L01 -> Gef",
            "?????:  e8 bf ff                PUSH            Gef",
            "?????:  b8                      RET_POPPED      ",
            "?????:  c9 8f 02 80 00 00       AND             L01,#8000 -> -(SP)",
            "?????:  a0 00 80 4d             JZ              (SP)+ [TRUE] ?????",
            "?????:  49 02 ff 00             AND             L01,#ff -> -(SP)",
            "?????:  cf 2f ?? ?? 00 05       LOADW           #????,(SP)+ -> L04",
            "?????:  52 05 03 ff             GET_PROP_ADDR   L04,#03 -> Gef",
            # ...routine continues...
        ],
        b"",
    ),
    "Unsigned__Compare": (
        [
            "?????:  61 01 02 ??             JE              L00,L01 [FALSE] ?????",
            "?????:  b1                      RFALSE          ",
            "?????:  42 01 00 ??             JL              L00,#00 [FALSE] ?????",
            "?????:  42 02 00 ??             JL              L01,#00 [TRUE] ?????",
            "?????:  b0                      RTRUE           ",
            "?????:  42 01 00 ??             JL              L00,#00 [TRUE] ?????",
            "?????:  42 02 00 ??             JL              L01,#00 [FALSE] ?????",
            "?????:  8b ff ff                RET             #ffff",
            "?????:  c9 8f 01 7f ff 03       AND             L00,#7fff -> L02",
            "?????:  c9 8f 02 7f ff 04       AND             L01,#7fff -> L03",
            "?????:  63 03 04 ??             JG              L02,L03 [FALSE] ?????",
            "?????:  b0                      RTRUE           ",
            "?????:  8b ff ff                RET             #ffff"
        ],
        b"",
    ),
    "Z__Region (long form)": (
        [
            "?????:  c1 93 01 00 ff ff c0    JE              L00,#00,#ffff [TRUE] RFALSE",
            "?????:  2d 02 01                STORE           L01,L00",
            "?????:  0f 1a 00 00             LOADW           #1a,#00 -> -(SP)",
            "?????:  e0 2b ?? ?? 02 00 00    CALL_VS         ????? (L01,(SP)+) -> -(SP)",
            "?????:  42 00 00 40             JL              (SP)+,#00 [FALSE] RFALSE",
            "?????:  42 01 01 cc             JL              L00,#01 [TRUE] ?????",
            "?????:  d5 1f ?? ?? ff 00       SUB             #????,#ff -> -(SP)",
            "?????:  63 01 00 41             JG              L00,(SP)+ [FALSE] RTRUE",
            "?????:  e0 23 ?? ?? 01 ?? ?? 00 CALL_VS         ????? (L00,S001) -> -(SP)",
            "?????:  42 00 00 c4             JL              (SP)+,#00 [TRUE] ?????",
            "?????:  9b 03                   RET             #03",
            "?????:  e0 23 ?? ?? 01 ?? ?? 00 CALL_VS         ????? (L00,#????) -> -(SP)",
            "?????:  42 00 00 c4             JL              (SP)+,#00 [TRUE] ?????",
            "?????:  9b 02                   RET             #02",
            "?????:  b1                      RFALSE          "
        ],
        b"",
    ),
    "Z__Region (short form)": (
        [
            "?????:  a0 01 c0                JZ              L00 [TRUE] RFALSE",
            "?????:  42 01 01 cc             JL              L00,#01 [TRUE] ?????",
            "?????:  d5 1f ?? ?? ff 00       SUB             #????,#ff -> -(SP)",
            "?????:  63 01 00 41             JG              L00,(SP)+ [FALSE] RTRUE",
            "?????:  e0 23 ?? ?? 01 ?? ?? 00 CALL_VS         ????? (L00,S001) -> -(SP)",
            "?????:  42 00 00 c4             JL              (SP)+,#00 [TRUE] ?????",
            "?????:  9b 03                   RET             #03",
            "?????:  e0 23 ?? ?? 01 ?? ?? 00 CALL_VS         ????? (L00,#????) -> -(SP)",
            "?????:  42 00 00 c4             JL              (SP)+,#00 [TRUE] ?????",
            "?????:  9b 02                   RET             #02",
            "?????:  b1                      RFALSE          "
        ],
        b"",
    ),
    "first_class": ( # Exists mainly to give a massive speedup to Mulldoon Legacy
        [
            "?????:  0d 02 01                STORE           L01,#01",
            "?????:  e0 27 ?? ?? 02 01 00    CALL_VS         ????? (L01,#01) -> -(SP)",
            "?????:  a0 00 d4                JZ              (SP)+ [TRUE] ?????",
            "?????:  c1 97 02 02 01 ce       JE              L01,#02,#01 [TRUE] ?????",
            "?????:  e0 2b ?? ?? 01 02 00    CALL_VS         ????? (L00,L01) -> -(SP)",
            "?????:  a0 00 c4                JZ              (SP)+ [TRUE] ?????",
            "?????:  ab 02                   RET             L01",
            "?????:  95 02                   INC             L01",
            "?????:  c3 8f 02 ?? ?? c5       JG              L01,#???? [TRUE] ?????",
            "?????:  8c ff db                JUMP            ?????",
            "?????:  b0                      RTRUE           "
        ],
        b"",
    ),
    "manual copy_table": (
        [
            "?????:  0d ?? ??                STORE           ???,#??",
            "?????:  42 ?? ?? 53             JL              ???,#?? [FALSE] ?????",
            "?????:  d0 2f ?? ?? ?? 00       LOADB           #????,??? -> -(SP)",
            "?????:  e2 2b ?? ?? ?? 00       STOREB          #????,???,(SP)+",
            "?????:  95 ??                   INC             ???",
            "?????:  8c ff ed                JUMP            ?????"
        ],
        b"\xFD\x07", # VAR:COPYT large, large, small
    ),
    "manual copy_table from variable": (
        [
            "?????:  0d ?? 00                STORE           ???,#00", # only works for offset = 0
            "?????:  42 ?? ?? 51             JL              ???,#?? [FALSE] ?????",
            "?????:  70 ?? ?? 00             LOADB           ???,??? -> -(SP)",
            "?????:  e2 2b ?? ?? ?? 00       STOREB          #????,???,(SP)+",
            "?????:  95 ??                   INC             ???",
            "?????:  8c ff ef                JUMP            ?????"
        ],
        b"\xFD\x87", # VAR:COPYT var, large, small
    ),
    "spaces": (
        [
            "?????:  e5 7f 20                PRINT_CHAR      ' '",
            "?????:  96 ff                   DEC             Gef",
            "?????:  a0 ff 3f f9             JZ              Gef [FALSE] ?????"
        ],
        b"\xBE\x07\xB4\x20\x00\x00\x20\x00\x00" # B4 is NOP0, 20 is NOP2
    ),
    "spaces": (
        [
            "?????:  e5 7f 20                PRINT_CHAR      ' '",
            "?????:  96 ff                   DEC             Gef",
            "?????:  a0 ff 3f f9             JZ              Gef [FALSE] ????"
        ],
        b"\xBE\x07\xB4\x20\x00\x00\x20\x00\x00" # B4 is NOP0, 20 is NOP2
    ),
    "safe prop_len": (
        [
            "?????:  52 ?? ?? ff             GET_PROP_ADDR   ???,#?? -> Gef",
            "?????:  a0 ff c5                JZ              Gef [TRUE] ?????",
            "?????:  a4 ff ff                GET_PROP_LEN    Gef -> Gef"
        ],
        b"\x5D"
    ),
    "safe prop_len": (
        [
            "?????:  72 ?? ?? ff             GET_PROP_ADDR   ???,??? -> Gef",
            "?????:  a0 ff c5                JZ              Gef [TRUE] ?????",
            "?????:  a4 ff ff                GET_PROP_LEN    Gef -> Gef"
        ],
        b"\x7D"
    ),
}

# ----------------------------------------------------------------------
# Call patterns:
# Each entry is (routine_name, pattern_lines, replacement_bytes)
# b"\xFF\xFF" in replacement is replaced with:
#     (routine_start_address // 4) as 16-bit big-endian
# ----------------------------------------------------------------------

CALL_PATTERNS = [
    ("OC__Cl",                 ["?????:  e0 2b ?? ?? ?? ?? 00    CALL_VS         ##### (???,???) -> -(SP)"],   b"\xBE\x06\x6B"), # long, var, var   -> byte, var, var   (to account for trashed address)
    ("OC__Cl",                 ["?????:  e0 2b ?? ?? ?? 00 00    CALL_VS         ##### (???,(SP)+) -> -(SP)"], b"\xBE\x06\x6B"), # long, var, var   -> byte, var, var   (to account for trashed address)
    ("OC__Cl",                 ["?????:  e0 23 ?? ?? ?? ?? ?? 00 CALL_VS         ##### (???,????) -> -(SP)"],  b"\xBE\x06\x63"), # long, var, long  -> byte, var, long  (to account for trashed address)
    ("OC__Cl",                 ["?????:  e0 23 ?? ?? ?? ?? ?? 00 CALL_VS         ##### (???,?????) -> -(SP)"], b"\xBE\x06\x63"), # long, var, long  -> byte, var, long  (to account for trashed address)
    ("OC__Cl",                 ["?????:  e0 27 ?? ?? ?? ?? 00    CALL_VS         ##### (???,???) -> -(SP)"],   b"\xBE\x06\x67"), # long, var, byte  -> byte, var, byte  (to account for trashed address)
    ("RA__Pr (short form)",    ["?????:  e0 2b ?? ?? ?? ?? 00    CALL_VS         ##### (???,???) -> -(SP)"],   b"\xBE\x0E\x6B"), # long, var, var   -> byte, var, var   (to account for trashed address)
    ("RA__Pr (short form)",    ["?????:  e0 2b ?? ?? ?? 00 00    CALL_VS         ##### (???,(SP)+) -> -(SP)"], b"\xBE\x0E\x6B"), # long, var, var   -> byte, var, var   (to account for trashed address)
    ("RA__Pr (short form)",    ["?????:  e0 23 ?? ?? ?? ?? ?? 00 CALL_VS         ##### (???,????) -> -(SP)"],  b"\xBE\x0E\x63"), # long, var, long  -> byte, var, long  (to account for trashed address)
    ("RA__Pr (short form)",    ["?????:  e0 23 ?? ?? ?? ?? ?? 00 CALL_VS         ##### (???,?????) -> -(SP)"], b"\xBE\x0E\x63"), # long, var, long  -> byte, var, long  (to account for trashed address)
    ("RA__Pr (short form)",    ["?????:  e0 27 ?? ?? ?? ?? 00    CALL_VS         ##### (???,???) -> -(SP)"],   b"\xBE\x0E\x67"), # long, var, byte  -> byte, var, byte  (to account for trashed address)
    ("RA__Pr (short form)",    ["?????:  e0 17 ?? ?? ?? ?? 00    CALL_VS         ##### (???,???) -> -(SP)"],   b"\xBE\x0E\x57"), # long, byte, byte -> byte, byte, byte (to account for tarshed address)
    ("RA__Pr (long form)",     ["?????:  e0 2b ?? ?? ?? ?? 00    CALL_VS         ##### (???,???) -> -(SP)"],   b"\xBE\x0E\x6B"), # long, var, var   -> byte, var, var   (to account for trashed address)
    ("RA__Pr (long form)",     ["?????:  e0 2b ?? ?? ?? 00 00    CALL_VS         ##### (???,(SP)+) -> -(SP)"], b"\xBE\x0E\x6B"), # long, var, var   -> byte, var, var   (to account for trashed address)
    ("RA__Pr (long form)",     ["?????:  e0 23 ?? ?? ?? ?? ?? 00 CALL_VS         ##### (???,????) -> -(SP)"],  b"\xBE\x0E\x63"), # long, var, long  -> byte, var, long  (to account for trashed address)
    ("RA__Pr (long form)",     ["?????:  e0 23 ?? ?? ?? ?? ?? 00 CALL_VS         ##### (???,?????) -> -(SP)"], b"\xBE\x0E\x63"), # long, var, long  -> byte, var, long  (to account for trashed address)
    ("RA__Pr (long form)",     ["?????:  e0 27 ?? ?? ?? ?? 00    CALL_VS         ##### (???,???) -> -(SP)"],   b"\xBE\x0E\x67"), # long, var, byte  -> byte, var, byte  (to account for trashed address)
    ("RA__Pr (long form)",     ["?????:  e0 17 ?? ?? ?? ?? 00    CALL_VS         ##### (???,???) -> -(SP)"],   b"\xBE\x0E\x57"), # long, byte, byte -> byte, byte, byte (to account for tarshed address)
    ("Unsigned__Compare",      ["?????:  e0 2b ?? ?? ?? 00 00    CALL_VS         ##### (???,???) -> -(SP)"],   b"\xBE\x08\x6B"), # long, var, var   -> byte, var, var   (to account for trashed address)
    ("Unsigned__Compare",      ["?????:  e0 2b ?? ?? ?? 00 00    CALL_VS         ##### (???,(SP)+) -> -(SP)"], b"\xBE\x08\x6B"), # long, var, var   -> byte, var, var   (to account for trashed address)
    ("Unsigned__Compare",      ["?????:  e0 23 ?? ?? ?? ?? ?? 00 CALL_VS         ##### (???,????) -> -(SP)"],  b"\xBE\x08\x63"), # long, var, long  -> byte, var, long  (to account for trashed address)
    ("Unsigned__Compare",      ["?????:  e0 23 ?? ?? ?? ?? ?? 00 CALL_VS         ##### (???,?????) -> -(SP)"], b"\xBE\x08\x63"), # long, var, long  -> byte, var, long  (to account for trashed address)
    ("Unsigned__Compare",      ["?????:  e0 27 ?? ?? ?? ?? 00    CALL_VS         ##### (???,???) -> -(SP)"],   b"\xBE\x08\x67"), # long, var, byte  -> byte, var, byte  (to account for trashed address)
    ("Z__Region (long form)",  ["?????:  d9 2f ?? ?? ?? ??       CALL_2S         ##### (???) -> ???"],         b"\xBE\x0F\x6F"), # long, var -> byte, var (to account for trashed address)
    ("Z__Region (short form)", ["?????:  d9 2f ?? ?? ?? ??       CALL_2S         ##### (???) -> ???"],         b"\xBE\x0F\x6F"), # long, var -> byte, var (to account for trashed address)
    ("first_class",            ["?????:  d9 2f ?? ?? ?? ??       CALL_2S         ##### (???) -> ???"],         b"\xBE\x05\x6F"), # long, var -> byte, var (to account for trashed address)
    ("first_class",            ["?????:  d9 2f ?? ?? ?? 00       CALL_2S         ##### (???) -> -(SP)"],       b"\xBE\x05\x6F"), # long, var -> byte, var (to account for trashed address)
]

# ----------------------------------------------------------------------

HEADER_RE = re.compile(
    r"^Resident data ends at ([0-9a-fA-F]+), "
    r"program starts at ([0-9a-fA-F]+), "
    r"file ends at ([0-9a-fA-F]+)\s*$"
)

def wildcard_line_to_regex(line: str) -> str:
    escaped = re.escape(line)
    return escaped.replace(r"\?", ".")

def compile_pattern(lines):
    parts = [wildcard_line_to_regex(line) for line in lines]
    return re.compile(r"\n".join(parts), re.MULTILINE)

def compile_call_patterns(lines, routine_addr: int):
    # In call patterns only:
    # '#' means a single hex digit (0-9a-f).
    # A run of #### must match the lowercase hex routine address exactly.
    # '?' means any single character.
    routine_hex = f"{routine_addr:x}"

    regex_lines = []
    for line in lines:
        i = 0
        out = ""
        while i < len(line):
            if line[i] == "#":
                j = i
                while j < len(line) and line[j] == "#":
                    j += 1
                run_len = j - i

                if run_len == len(routine_hex):
                    out += re.escape(routine_hex)
                else:
                    out += f"[0-9a-f]{{{run_len}}}"

                i = j
            elif line[i] == "?":
                out += "."
                i += 1
            else:
                out += re.escape(line[i])
                i += 1

        regex_lines.append(out)

    return re.compile(r"\n".join(regex_lines), re.MULTILINE)

def run_txd(input_path: Path, output_path: Path) -> None:
    if shutil.which("txd") is None:
        sys.exit("Error: 'txd' not found on PATH.")

    with output_path.open("w", encoding="utf-8", newline="\n") as out_f:
        result = subprocess.run(
            ["txd", "-d", "-n", str(input_path)],
            stdout=out_f,
            stderr=subprocess.PIPE,
            text=True,
        )

    if result.returncode != 0:
        print(f"Warning: txd exited with code {result.returncode}", file=sys.stderr)
        if result.stderr:
            print(result.stderr, file=sys.stderr)

def validate_header(first_line: str) -> None:
    m = HEADER_RE.match(first_line.strip())
    if not m:
        sys.exit("Error: malformed or missing txd header line.")
    try:
        int(m.group(1), 16)
        int(m.group(2), 16)
        int(m.group(3), 16)
    except ValueError:
        sys.exit("Error: invalid hexadecimal values in header line.")

def extract_address(text: str, match_start: int) -> int:
    line_start = text.rfind("\n", 0, match_start) + 1
    addr_text = text[line_start:line_start + 5].strip()
    try:
        return int(addr_text, 16)
    except ValueError:
        sys.exit(f"Error: failed to parse address '{addr_text}'.")

def apply_replacement(binary: bytearray, address: int, replacement: bytes):
    end_address = address + len(replacement)
    if end_address > len(binary):
        sys.exit(
            f"Error: replacement at {address:04x} exceeds file length."
        )
    binary[address:end_address] = replacement

def substitute_ff_ff(replacement: bytes, routine_address: int) -> bytes:
    if b"\xFF\xFF" not in replacement:
        return replacement

    value = routine_address // 4
    if not (0 <= value <= 0xFFFF):
        sys.exit("Error: packed address out of 16-bit range. (Something must be malformed - stopping now.)")

    be = value.to_bytes(2, "big")
    return replacement.replace(b"\xFF\xFF", be)

def parse_instruction(line):
    # valid instruction lines have at least 33 characters and ":  " at index 5.
    if len(line) < 33 or line[5:8] != ":  ":
        return None
    
    addr = line[0:5]
    hex_data = line[8:32].strip()
    opcode = line[32:48].strip()
    params = line[48:].strip()
    return addr, hex_data, opcode, params

def get_next_instruction(lines_array, start_idx):
    for idx in range(start_idx, len(lines_array)):
        line = lines_array[idx]
        
        # validation fails upon encountering a blank line or new routine
        if not line.strip() or line.startswith("Routine "):
            return idx, None
            
        parsed = parse_instruction(line)
        if parsed:
            return idx, parsed
            
        # if it wasn't parsed and wasn't blank, was overflow; keep looking
    return len(lines_array), None
        
# main code
parser = argparse.ArgumentParser(description="Apply Zym II accelerations to Z-code story files.")
parser.add_argument("input", help="Input Z-code file")
parser.add_argument("output", nargs="?", help="Output file (optional)")
args = parser.parse_args()

input_path = Path(args.input)
if not input_path.is_file():
    sys.exit(f"Error: input file '{input_path}' not found.")

output_path = (
    Path(args.output)
    if args.output
    else input_path.with_name("a_" + input_path.name)
)

binary = bytearray(input_path.read_bytes())
if binary[0] != 4 and binary[0] != 5 and binary[0] != 8:
    sys.exit("Acceleration is intended for Z-machine versions 4, 5, and 8 only; aborting.")

# pattern search
with tempfile.TemporaryDirectory() as tmpdir:
    tmp_path = Path(tmpdir) / "temp.txd"
    run_txd(input_path, tmp_path)

    if not tmp_path.is_file():
        sys.exit("Error: txd did not produce expected disassembly file.")

    text = tmp_path.read_text(encoding="utf-8")
    lines = text.splitlines()
    if not lines:
        sys.exit("Error: txd disassembly output is empty.")

    validate_header(lines[0])

    total_replacements = 0
    routine_addresses = {}

    # phase 1: find routines/basic substitutions
    for name, (pattern_lines, replacement) in ROUTINE_PATTERNS.items():
        regex = compile_pattern(pattern_lines)
        matches = list(regex.finditer(text))

        addrs = []
        for m in matches:
            addr = extract_address(text, m.start())
            if name == "RA__Pr (long form)" or name == "RA__Pr (short form)":
                # danger check: make sure RA__Pr is actually using Geb for "self" (but allow multiple library versions)
                if binary[addr+246] != 0xFB and binary[addr+231] != 0xFB and binary[addr+264] == 0xFB:
                    continue
            addrs.append(addr)

        if not matches or not addrs:
            routine_addresses[name] = []
            continue

        routine_addresses[name] = addrs

        for a in addrs:
            print(f"{name} found at 0x{a:04x}")
        
        # special logic
        first_addr = addrs[0]
        if name == "OC__Cl" and first_addr is not None:
            # OC__Cl: save -(object_count - 254) to bytes 0x38-0x39 of header
            offset = first_addr + 6
            num = int.from_bytes(binary[offset:offset+2], "big")
            result = -(num - 254)
            result &= 0xFFFF
            binary[0x38:0x3A] = result.to_bytes(2, "little")
            
        if name == "safe prop_len":
            # prop_len: burn the extra bytes
            for addr in addrs:
                binary[addr + 4] = 0x20 # NOP2, burn 3 bytes
                binary[addr + 7] = 0x20 # NOP2, burn 3 bytes

        if name == "Z__Region (long form)" and first_addr is not None:
            # Z__Region (long form)
            # save -(object_count - 254) to bytes 0x38-0x39 of header
            offset = first_addr + 31
            num = int.from_bytes(binary[offset:offset+2], "big")
            result = -(num - 254)
            result &= 0xFFFF
            binary[0x38:0x3A] = result.to_bytes(2, "little")
            # save first_string to bytes 0x28-0x29 of header
            offset = first_addr + 44
            num = int.from_bytes(binary[offset:offset+2], "big")
            binary[0x28:0x2A] = num.to_bytes(2, "little")
            # save first_routine to bytes 0x2A-0x2B of header
            offset = first_addr + 58
            num = int.from_bytes(binary[offset:offset+2], "big")
            binary[0x2A:0x2C] = num.to_bytes(2, "little")
            
        if name == "Z__Region (short form)" and first_addr is not None:
            # Z__Region (short form)
            # save -(object_count - 254) to bytes 0x38-0x39 of header
            offset = first_addr + 9
            num = int.from_bytes(binary[offset:offset+2], "big")
            result = -(num - 254)
            result &= 0xFFFF
            binary[0x38:0x3A] = result.to_bytes(2, "little")
            # save first_string to bytes 0x28-0x29 of header
            offset = first_addr + 22
            num = int.from_bytes(binary[offset:offset+2], "big")
            binary[0x28:0x2A] = num.to_bytes(2, "little")
            # save first_routine to bytes 0x2A-0x2B of header
            offset = first_addr + 36
            num = int.from_bytes(binary[offset:offset+2], "big")
            binary[0x2A:0x2C] = num.to_bytes(2, "little")
            
        if name == "spaces":
            # spaces: burn the extra bytes
            for addr in addrs:
                binary[addr + 4] = 0x20 # NOP2, burn 3 bytes
                binary[addr + 7] = 0x20 # NOP2, burn 3 bytes
                
        if name == "manual copy_table":
            # raw copy replaced by COPYT: insert parameters and jump
            for addr in addrs:
                offset = binary[addr+2]
                src  = int.from_bytes(binary[addr+9:addr+11], "big") + offset
                dest = int.from_bytes(binary[addr+15:addr+17], "big") + offset
                size = binary[addr+5] - offset
                binary[addr+2:addr+4] = src.to_bytes(2, "little")
                binary[addr+4:addr+6] = dest.to_bytes(2, "little")
                binary[addr+6] = size
                binary[addr+7] = 0x8C # JUMP +16
                binary[addr+8] = 0x00
                binary[addr+9] = 0x10
                
        if name == "manual copy_table from variable":
            # raw copy replaced by COPYT: insert parameters and jump
            for addr in addrs:
                src  = binary[addr+8]
                dest = int.from_bytes(binary[addr+13:addr+15], "big")
                size = binary[addr+5]
                binary[addr+2] = src
                binary[addr+3:addr+5] = dest.to_bytes(2, "little")
                binary[addr+5] = size
                binary[addr+6] = 0x8C # JUMP +15
                binary[addr+7] = 0x00
                binary[addr+8] = 0x0F

        # apply replacements
        for m in matches:
            addr = extract_address(text, m.start())
            apply_replacement(binary, addr, replacement)
            total_replacements += 1

    # phase 2: replace routine calls
    total_matches = defaultdict(int)
    for routine_name, pattern_lines, replacement in CALL_PATTERNS:
        routine_addrs = routine_addresses.get(routine_name, [])
        if not routine_addrs:
            continue

        for routine_addr in routine_addrs:
            regex = compile_call_patterns(pattern_lines, routine_addr - 1)
            matches = list(regex.finditer(text))
            if not matches:
                continue

            adjusted_replacement = substitute_ff_ff(replacement, routine_addr)

            for m in matches:
                addr = extract_address(text, m.start())
                apply_replacement(binary, addr, adjusted_replacement)
                total_replacements += 1
                total_matches[routine_name] += 1
                
    # print results
    for routine_name in total_matches:
        print(routine_name + ": " + str(total_matches[routine_name]) + " call(s)")

    # phase 3: objectloop search
    i = 0
    while i < len(lines):
        parsed = parse_instruction(lines[i])
        if not parsed:
            i += 1
            continue
            
        addr_1, hex_1, op_1, params_1 = parsed
        
        # =====================================================================
        # objectloop (x in y) (STORE -> JIN... INC -> JG -> JUMP)
        # =====================================================================
        
        # match top pattern
        m_store = re.match(r'^L([0-9a-fA-F]{2}),#01$', params_1)
        if op_1 == "STORE" and m_store:
            l_var_1 = m_store.group(1)
            highest_obj = 0
            
            # check next instruction for JIN L??,G?? [FALSE] $$$$$
            idx_2, parsed_2 = get_next_instruction(lines, i + 1)
            if parsed_2 and parsed_2[2] == "JIN":
                addr_2, _, op_2, params_2 = parsed_2
                m_jin = re.match(r'^L([0-9a-fA-F]{2}),G([0-9a-fA-F]{2})\s+\[FALSE\]\s+([0-9a-fA-F]{5})$', params_2)
                
                if m_jin and m_jin.group(1) == l_var_1: # L?? values must match
                    g_var = m_jin.group(2)
                    target_false = m_jin.group(3)
                    jin_addr = addr_2
                    
                    # validation - scan forward for bottom pattern
                    j = idx_2 + 1
                    match_found = False
                    
                    while j < len(lines):
                        # fail validation upon hitting a blank line or EOF
                        if not lines[j].strip(): 
                            break
                        
                        p_bot = parse_instruction(lines[j])
                        if not p_bot:
                            j += 1
                            continue
                            
                        b_addr, b_hex, b_op, b_params = p_bot
                        
                        # look for INC at the bottom address
                        if b_addr.strip() == target_false.strip() and b_op == "INC":
                            m_inc = re.match(r'^L([0-9a-fA-F]{2})$', b_params)
                            if m_inc and m_inc.group(1) == l_var_1:
                                
                                # next instruction must be JG L??,#???? [TRUE] ?????, matching address
                                idx_jg, p_jg = get_next_instruction(lines, j + 1)
                                if p_jg and p_jg[2] == "JG":
                                    m_jg = re.match(r'^L([0-9a-fA-F]{2}),#[0-9a-fA-F]{4}\s+\[TRUE\]\s+([0-9a-fA-F]{5})$', p_jg[3])
                                    if m_jg and m_jg.group(1) == l_var_1:
                                        highest_obj = int(m_jg.group(0)[5:9], 16)
                                        target_true = m_jg.group(2)
                                        
                                        # next instruction must be JUMP ?????, matching address
                                        idx_jump, p_jump = get_next_instruction(lines, idx_jg + 1)
                                        if p_jump and p_jump[2] == "JUMP" and p_jump[3].strip() == jin_addr.strip():
                                            
                                            # the true target must match the address immediately following JUMP
                                            idx_after, p_after = get_next_instruction(lines, idx_jump + 1)
                                            if p_after and p_after[0].strip() == target_true.strip():
                                                match_found = True
                                                break
                        j += 1

                    # handle a successful match
                    if match_found:
                        # prep variables
                        local_var_num = int(l_var_1, 16)
                        global_var_num = int(g_var, 16)
                        addr_start = int(addr_2, 16)
                        addr_end = int(target_true, 16)
                        
                        # save highest object address to byte 0x3A-0x3B of header
                        result = highest_obj*14 + int.from_bytes(binary[10:12], "big")
                        existing = int.from_bytes(binary[0x3A:0x3C], "little")
                        if existing == 0 or existing == result: # final check: iterating all objects
                            binary[0x3A:0x3C] = result.to_bytes(2, "little")
                            print(f"objectloop (x in y) found at 0x{addr_start:04x}-0x{addr_end:04x}")
                            total_replacements += 1
                        
                        # replace call
                        binary[addr_start] = 0xDD
        
        i += 1

# done, write file
if total_replacements > 0:
    output_path.write_bytes(binary)
    print(f"\n{total_replacements} acceleration(s) made.")
    print(f"Output written to '{output_path}'.")
else:
    print("No accelerations found; no output file has been written.")
