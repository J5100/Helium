#!/usr/bin/env python3
"""Add LC_LOAD_DYLIB @executable_path/<name> to a thin Mach-O executable."""
import sys
import lief

if len(sys.argv) != 4:
    raise SystemExit("usage: inject_dylib.py <thin-macho> <dylib-name> <output>")
src, name, out = sys.argv[1:4]
binary = lief.MachO.parse(src).at(0)
if binary is None:
    raise SystemExit("not a Mach-O: " + src)
cmd = lief.MachO.DylibCommand.load_dylib("@executable_path/" + name)
binary.add(cmd)
binary.write(out)
print("injected", name, "into", out)
