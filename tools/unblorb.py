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

import sys
import os
import struct
import argparse

def extract_zcod(blorb_path):
    if not os.path.isfile(blorb_path):
        print(f"Error: File '{blorb_path}' not found.")
        sys.exit(1)

    with open(blorb_path, 'rb') as f:
        # read the 12-byte IFF header
        header = f.read(12)
        if len(header) < 12:
            print(f"Error: Not a valid Blorb file.")
            sys.exit(1)

        # unpack as big-endian 4-byte string, 4-byte unsigned int, 4-byte string
        form_id, form_len, form_type = struct.unpack('>4sI4s', header)

        if form_id != b'FORM' or form_type != b'IFRS':
            print(f"Error: Not a valid Blorb file.")
            sys.exit(1)

        # iterate through the chunks inside the FORM
        while True:
            chunk_header = f.read(8)
            if not chunk_header:
                break # end of file
            if len(chunk_header) < 8:
                break # incomplete chunk header, ignore trailing garbage

            chunk_id, chunk_len = struct.unpack('>4sI', chunk_header)

            if chunk_id == b'ZCOD':
                # found the Z-code segment! read the exact chunk length
                zcod_data = f.read(chunk_len)
                if len(zcod_data) < chunk_len:
                    print("Error: Truncated ZCOD chunk.")
                    sys.exit(1)

                if not zcod_data:
                    print("Error: ZCOD chunk is empty.")
                    sys.exit(1)
                
                # output the file
                z_version = zcod_data[0]
                base_name = os.path.splitext(blorb_path)[0]
                out_filename = f"{base_name}.z{z_version}"
                with open(out_filename, 'wb') as out_f:
                    out_f.write(zcod_data)
                
                # success
                print(f"Extracted Z-code game to '{out_filename}'.")
                return

            else:
                # not a ZCOD chunk, skip it
                f.seek(chunk_len, os.SEEK_CUR)

            # chunks are always padded to an even byte boundary
            if chunk_len % 2 != 0:
                f.seek(1, os.SEEK_CUR)

    print("Error: Could not find valid Z-code game in the provided Blorb file.")
    sys.exit(1)

# main
parser = argparse.ArgumentParser(description="Extracts a raw Z-code game from a Blorb file (.zblorb).")
parser.add_argument("file", help=".zblorb file to process")
args = parser.parse_args()

extract_zcod(args.file)
