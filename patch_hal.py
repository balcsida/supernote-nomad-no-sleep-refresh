#!/usr/bin/env python3
"""Patch the Supernote e-ink composer HAL (hwcomposer.rk30board.so, Chauvet 3.32.46).

Usage: patch_hal.py hwcomposer.rk30board.orig.so hwcomposer.rk30board.so

1. tcon_display_jpg: the "keep UI + sleeping label" sleep frame is queued with
   engine mode 3 (GC, full flash). Use 4 (GL, no flash) like the HAL's own
   delayed-GC path does.
2. tcon_display_prepare_display_ctrls: on the first frame after resume the HAL
   sets the GC flag when the sleep-GC delay is 0. NOP that branch so it takes
   the existing "NoGC after resume" path.
"""
import hashlib, sys

PATCHES = [  # (file offset, original bytes, new bytes)
    (0x23F20, bytes.fromhex("77008052"), bytes.fromhex("97008052")),  # mov w23,#3 -> #4
    (0x34BD8, bytes.fromhex("080c0034"), bytes.fromhex("1f2003d5")),  # cbz w8,<setGC> -> nop
]

STOCK_SHA256 = "5c1ec7b4ba5b548f2e124af9d41f3fffdd0c3173ac58bed069e74983b7f04bfb"
PATCHED_SHA256 = "48c66a3a5bd29091eee27cf9ab1e5eecce5ad4146aa45ddebf557bd17dc1c986"

data = bytearray(open(sys.argv[1], "rb").read())
if hashlib.sha256(data).hexdigest() != STOCK_SHA256:
    sys.exit(f"{sys.argv[1]}: not the stock Chauvet 3.32.46 display HAL (other firmware, or already patched)")
for off, old, new in PATCHES:
    assert data[off:off + 4] == old, f"unexpected bytes at {off:#x}: {data[off:off+4].hex()} (different HAL build?)"
    data[off:off + 4] = new
assert hashlib.sha256(data).hexdigest() == PATCHED_SHA256
open(sys.argv[2], "wb").write(data)
print("ok:", sys.argv[2])
