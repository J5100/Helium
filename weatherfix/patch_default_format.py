# -*- coding: utf-8 -*-
"""Replace the hard-coded default weather format in the precompiled Helium app.

Reason: the working v1.0.x package keeps the upstream Helium app binary and only
injects a dylib. The default format is a Swift string literal shared by three
call sites (State default, TextField placeholder, memberwise init default).
The new format is 3 bytes longer than the old literal, so it is written into
the zero padding immediately before the old literal and the three adrp/add +
length references are retargeted. No other cstring is moved.

Usage: python patch_default_format.py Payload/Helium.app/Helium
"""
import struct
import sys
from pathlib import Path

if len(sys.argv) != 2:
    raise SystemExit("usage: python patch_default_format.py Payload/Helium.app/Helium")
BIN = Path(sys.argv[1]).resolve()
OLD = "{i}{n}{lt}°~{ht}°({t}°,{bt}°)💧{h}%".encode("utf-8")
NEW = "{l}{i}{n}{ts}({lts}~{hts})[湿度{h}%][{pg}]".encode("utf-8")
OLD_OFF = 0x14d910
NEW_OFF = 0x14d908
OLD_END = OLD_OFF + len(OLD) + 1          # include old NUL terminator
# (file offset, original word, new immediate / field)
ADD_SITES = [0x9bda4, 0xae6d8, 0xbddbc]  # add x0, x0, #0x910 -> #0x908
LEN_SITES = [0x9bda8, 0xae6dc, 0xbddc0]  # mov wN, #0x29 -> #0x2c
OLD_ADD = 0x91244000                      # add x0, x0, #0x910
NEW_ADD = 0x91242000                      # add x0, x0, #0x908
OLD_LEN = {0x9bda8: 0x52800528, 0xae6dc: 0x52800529, 0xbddc0: 0x52800528}
NEW_LEN = 0x2C                            # 44 bytes, UTF-8

def main():
    b = bytearray(BIN.read_bytes())
    assert len(OLD) == 41 and len(NEW) == 44, (len(OLD), len(NEW))
    assert NEW_OFF + len(NEW) + 1 <= OLD_END, "new literal does not fit before next string"
    assert b[OLD_OFF:OLD_OFF + len(OLD)] == OLD, "old literal not found at expected offset"
    assert b[OLD_OFF + len(OLD)] == 0
    gap = bytes(b[NEW_OFF:OLD_OFF])
    assert set(gap) == {0}, "padding before old literal is not zero-filled"
    assert b[OLD_END:OLD_END + 15] == b"116.40,39.90\x00\x00\x00", "next cstring changed; abort"
    for off in ADD_SITES:
        assert struct.unpack_from("<I", b, off)[0] == OLD_ADD, hex(off)
    for off, old in OLD_LEN.items():
        assert struct.unpack_from("<I", b, off)[0] == old, hex(off)

    # 1) zero the old slot (incl. gap) and write the new literal + NUL.
    b[NEW_OFF:OLD_END] = bytes(OLD_END - NEW_OFF)
    b[NEW_OFF:NEW_OFF + len(NEW)] = NEW
    assert b[NEW_OFF + len(NEW)] == 0

    # 2) retarget the three literal addresses: adrp page unchanged, add #0x910 -> #0x908.
    for off in ADD_SITES:
        struct.pack_into("<I", b, off, NEW_ADD)

    # 3) retarget the three lengths: mov wN,#41 -> #44.
    for off, old in OLD_LEN.items():
        w = old
        # MOVZ Wd,#imm16: opcode 0x52800000 | imm16<<5 | Rd
        rd = w & 0x1F
        assert (w & 0xFF800000) == 0x52800000, hex(w)
        struct.pack_into("<I", b, off, 0x52800000 | (NEW_LEN << 5) | rd)

    assert OLD not in b
    BIN.write_bytes(b)
    print("patched", BIN)
    print("new literal at file offset", hex(NEW_OFF), "va", hex(0x100000000 + NEW_OFF), "bytes", len(NEW))
    print("add sites", [hex(x) for x in ADD_SITES], "len sites", [hex(x) for x in LEN_SITES])

if __name__ == "__main__":
    main()
