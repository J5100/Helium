"""给 dylib 注入 LC_LOAD_DYLIB（libobjc / libSystem / Foundation / UIKit），
让 dyld 像正常产物一样先把这些库拉进来（SecretFriends 就是这么跑的）。"""
import struct, sys

SRC = sys.argv[1] if len(sys.argv) > 1 else r"build\MiYouHide-raw.dylib"
DST = sys.argv[2] if len(sys.argv) > 2 else r"build\MiYouHide.dylib"

LIBS = [
    "/usr/lib/libSystem.B.dylib",
    "/usr/lib/libobjc.A.dylib",
    "/System/Library/Frameworks/Foundation.framework/Foundation",
    "/System/Library/Frameworks/UIKit.framework/UIKit",
    "/System/Library/Frameworks/CoreLocation.framework/CoreLocation",
]

d = bytearray(open(SRC, 'rb').read())
magic, cpu, sub, ft, ncmds, sizeofcmds, flags, res = struct.unpack_from('<IIIIIIII', d, 0)
assert magic == 0xfeedfacf, hex(magic)

# 找 __TEXT 段起点，确认没覆盖数据
text_off = None
off = 32
for _ in range(ncmds):
    cmd, cs = struct.unpack_from('<II', d, off)
    if cmd == 0x19:
        vm, vs, fo, fs = struct.unpack_from('<QQQQ', d, off+24)
        if vm == 0:
            text_off = fo
    off += cs

insert_at = 32 + sizeofcmds
limit = text_off if text_off else 0x4000
added = b''
for lib in LIBS:
    name = lib.encode() + b'\0'
    cmdsize = (24 + len(name) + 7) & ~7
    cmd = struct.pack('<IIIIII', 0xC, cmdsize, 24, 2, 0x10000, 0x10000) + name
    cmd += b'\0' * (cmdsize - len(cmd))
    added += cmd

new_size = sizeofcmds + len(added)
print('load commands: %d -> %d bytes (limit %d)' % (sizeofcmds, new_size, limit - 32))
assert 32 + new_size <= limit, '没有足够空间放新的 load command'

d[insert_at:insert_at+len(added)] = added
struct.pack_into('<II', d, 16, ncmds + len(LIBS), new_size)

open(DST, 'wb').write(d)
print('written', DST, len(d))

# 复核
d2 = open(DST, 'rb').read()
n2, s2 = struct.unpack_from('<II', d2, 16)
off = 32
for _ in range(n2):
    cmd, cs = struct.unpack_from('<II', d2, off)
    if cmd == 0xC:
        n = struct.unpack_from('<I', d2, off+8)[0]
        print('  LC_LOAD_DYLIB', d2[off+n:d2.index(b'\0', off+n)].decode())
    off += cs

