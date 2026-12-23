#!/usr/bin/env python3
"""Remove the launcher's forced full e-ink refresh 800 ms after every wake.

Usage: patch_launcher.py SupernoteLauncher.orig.apk SupernoteLauncher.apk

NOPs the single `refreshHandler.sendEmptyMessageDelayed(0, 800)` call in
GestureService$31.on() (the SCREEN_ON listener), in place: no byte moves, so the
APK signing block stays valid enough for a system-partition scan (which reads
the certs but does not check content digests).
"""
import hashlib, struct, sys, zipfile, zlib

CLASS = "Lcom/ratta/supernote/launcher/service/GestureService$31;"
METHOD = "on"
CALLEE = "sendEmptyMessageDelayed"
STOCK_SHA256 = "9902d396b54014649375a1e56240fc17cd1eb1ba6a24cc9208adca03eb119aa7"
PATCHED_SHA256 = "ca72706ad6063622ac06b97579fc6d1b190ecfd02d7ad183ac19b2d297a09bfe"


def uleb(b, o):
    r = s = 0
    while True:
        c = b[o]; o += 1
        r |= (c & 0x7F) << s; s += 7
        if c < 0x80:
            return r, o


def patch_dex(dex):
    """Return patched dex bytes, or None if CLASS is not defined in this dex."""
    u4 = lambda o: struct.unpack_from("<I", dex, o)[0]
    u2 = lambda o: struct.unpack_from("<H", dex, o)[0]
    str_off, type_off, meth_n, meth_off, cls_n, cls_off = (
        u4(0x3C), u4(0x44), u4(0x58), u4(0x5C), u4(0x60), u4(0x64))

    def string(i):
        _, o = uleb(dex, u4(str_off + 4 * i))
        return dex[o:dex.index(b"\0", o)].decode("utf-8", "replace")

    type_name = lambda i: string(u4(type_off + 4 * i))
    meth_name = lambda i: string(u4(meth_off + 8 * i + 4))

    for c in range(cls_n):
        base = cls_off + 32 * c
        if type_name(u4(base)) != CLASS:
            continue
        o = u4(base + 24)  # class_data_off
        sf, o = uleb(dex, o); inf, o = uleb(dex, o)
        dm, o = uleb(dex, o); vm, o = uleb(dex, o)
        for _ in range(2 * (sf + inf)):
            _, o = uleb(dex, o)
        hits = []
        for count in (dm, vm):
            idx = 0
            for _ in range(count):
                d, o = uleb(dex, o); idx += d
                _, o = uleb(dex, o)
                code, o = uleb(dex, o)
                if code and meth_name(idx) == METHOD:
                    hits.append(code)
        assert len(hits) == 1, f"expected one {METHOD}(), found {len(hits)}"
        insns = hits[0] + 16
        size = u4(hits[0] + 12) * 2
        callees = {struct.pack("<H", i) for i in range(min(meth_n, 0x10000))
                   if meth_name(i) == CALLEE}
        # invoke-virtual {4 regs} (6e 40 BBBB xxxx), preceded by const-wide/16 vX, 800
        found = [p for p in range(insns, insns + size - 5, 2)
                 if dex[p] == 0x6E and dex[p + 1] == 0x40 and dex[p + 2:p + 4] in callees]
        assert len(found) == 1, f"expected one {CALLEE} call, found {len(found)}"
        p = found[0]
        assert b"\x20\x03" in dex[p - 8:p], "the 800 ms delay constant is not next to the call"
        out = bytearray(dex)
        out[p:p + 6] = b"\0" * 6  # three nops
        out[12:32] = hashlib.sha1(out[32:]).digest()
        out[8:12] = struct.pack("<I", zlib.adler32(bytes(out[12:])))
        return bytes(out)
    return None


def main(src, dst):
    apk = bytearray(open(src, "rb").read())
    if hashlib.sha256(apk).hexdigest() != STOCK_SHA256:
        sys.exit(f"{src}: not the stock Chauvet 3.32.46 launcher (other firmware, or already patched)")
    done = 0
    with zipfile.ZipFile(src) as z:
        for info in z.infolist():
            if not (info.filename.startswith("classes") and info.filename.endswith(".dex")):
                continue
            assert info.compress_type == 0 and not info.flag_bits & 8, "dex must be stored, no data descriptor"
            new = patch_dex(z.read(info))
            if new is None:
                continue
            h = info.header_offset
            nlen, xlen = struct.unpack_from("<HH", apk, h + 26)
            data = h + 30 + nlen + xlen
            assert len(new) == info.file_size
            old_crc = struct.pack("<I", info.CRC)
            new_crc = struct.pack("<I", zlib.crc32(new))
            apk[data:data + len(new)] = new
            assert apk[h + 14:h + 18] == old_crc
            apk[h + 14:h + 18] = new_crc
            # central directory entry: signature, 12 bytes, then CRC at +16
            pos, cd_hits = 0, []
            while (pos := apk.find(b"PK\x01\x02", pos)) != -1:
                if (apk[pos + 16:pos + 20] == old_crc
                        and struct.unpack_from("<I", apk, pos + 42)[0] == h):
                    cd_hits.append(pos)
                pos += 4
            assert len(cd_hits) == 1, "central directory entry not found"
            apk[cd_hits[0] + 16:cd_hits[0] + 20] = new_crc
            done += 1
            print(f"patched {info.filename}")
    assert done == 1, f"expected to patch one dex, patched {done}"
    assert hashlib.sha256(apk).hexdigest() == PATCHED_SHA256
    open(dst, "wb").write(apk)
    with zipfile.ZipFile(dst) as z:  # self-check: every entry still passes its CRC
        assert z.testzip() is None
    assert len(apk) == len(open(src, "rb").read())
    print("ok:", dst)


if __name__ == "__main__":
    main(sys.argv[1], sys.argv[2])
