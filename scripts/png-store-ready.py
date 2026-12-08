#!/usr/bin/env python3
"""Maakt een PNG klaar voor App Store Connect: geen alfakanaal, exact de gevraagde maat.

Gebruik: png-store-ready.py <bestand.png> <BREEDTExHOOGTE>

- RGBA (8 bit) wordt RGB op een witte achtergrond; het bestand wordt ter plekke vervangen.
- RGB (8 bit) blijft ongewijzigd.
- Stopt met exitcode 1 als de maat afwijkt of het formaat niet wordt ondersteund.
Alleen de standaardbibliotheek, zodat het op elke runner werkt.
"""
import struct
import sys
import zlib

SIGNATURE = b"\x89PNG\r\n\x1a\n"


def read_chunks(data):
    if not data.startswith(SIGNATURE):
        raise ValueError("geen PNG-bestand")
    pos = len(SIGNATURE)
    while pos < len(data):
        (length,) = struct.unpack(">I", data[pos : pos + 4])
        ctype = data[pos + 4 : pos + 8]
        yield ctype, data[pos + 8 : pos + 8 + length]
        pos += 12 + length


def chunk(ctype, body):
    return struct.pack(">I", len(body)) + ctype + body + struct.pack(">I", zlib.crc32(ctype + body) & 0xFFFFFFFF)


def paeth(a, b, c):
    p = a + b - c
    pa, pb, pc = abs(p - a), abs(p - b), abs(p - c)
    if pa <= pb and pa <= pc:
        return a
    return b if pb <= pc else c


def unfilter(raw, width, height, bpp):
    stride = width * bpp
    out = bytearray()
    prev = bytearray(stride)
    pos = 0
    for _ in range(height):
        ftype = raw[pos]
        line = bytearray(raw[pos + 1 : pos + 1 + stride])
        pos += 1 + stride
        for i in range(stride):
            a = line[i - bpp] if i >= bpp else 0
            b = prev[i]
            c = prev[i - bpp] if i >= bpp else 0
            if ftype == 1:
                line[i] = (line[i] + a) & 0xFF
            elif ftype == 2:
                line[i] = (line[i] + b) & 0xFF
            elif ftype == 3:
                line[i] = (line[i] + ((a + b) >> 1)) & 0xFF
            elif ftype == 4:
                line[i] = (line[i] + paeth(a, b, c)) & 0xFF
            elif ftype != 0:
                raise ValueError(f"onbekend filtertype {ftype}")
        out += line
        prev = line
    return out


def main(path, expect):
    want_w, want_h = (int(x) for x in expect.lower().split("x"))
    data = open(path, "rb").read()
    chunks = list(read_chunks(data))
    ihdr = next(body for ctype, body in chunks if ctype == b"IHDR")
    width, height, depth, color, _, _, interlace = struct.unpack(">IIBBBBB", ihdr)
    if (width, height) != (want_w, want_h):
        print(f"FOUT {path}: {width}x{height}, verwacht {want_w}x{want_h}")
        return 1
    if depth != 8 or interlace != 0 or color not in (2, 6):
        print(f"FOUT {path}: niet-ondersteund PNG-formaat (bitdiepte {depth}, kleurtype {color}, interlace {interlace})")
        return 1
    if color == 2:
        print(f"ok {path}: {width}x{height}, RGB zonder alfakanaal")
        return 0

    raw = zlib.decompress(b"".join(body for ctype, body in chunks if ctype == b"IDAT"))
    rgba = unfilter(raw, width, height, 4)
    if rgba[3::4].count(255) == width * height:
        # Volledig dekkend (gewone schermafdruk): alleen het alfakanaal weglaten.
        del rgba[3::4]
        pixels = rgba
    else:
        # Over wit samenvoegen.
        pixels = bytearray()
        for x in range(0, len(rgba), 4):
            a = rgba[x + 3]
            pixels += bytes(((v * a + 255 * (255 - a)) // 255) for v in rgba[x : x + 3])
    stride = width * 3
    rgb = bytearray()
    for y in range(height):
        rgb.append(0)  # filter 0 per regel
        rgb += pixels[y * stride : (y + 1) * stride]
    new_ihdr = struct.pack(">IIBBBBB", width, height, 8, 2, 0, 0, 0)
    # Kleurprofiel en andere hulpchunks (iCCP, sRGB, gAMA, cHRM, pHYs) blijven behouden; tRNS hoort bij alfa en vervalt.
    extra = b"".join(chunk(ctype, body) for ctype, body in chunks if ctype not in (b"IHDR", b"IDAT", b"IEND", b"tRNS"))
    out = SIGNATURE + chunk(b"IHDR", new_ihdr) + extra + chunk(b"IDAT", zlib.compress(bytes(rgb), 9)) + chunk(b"IEND", b"")
    open(path, "wb").write(out)
    print(f"ok {path}: {width}x{height}, alfakanaal verwijderd")
    return 0


if __name__ == "__main__":
    if len(sys.argv) != 3:
        print(__doc__)
        sys.exit(2)
    try:
        sys.exit(main(sys.argv[1], sys.argv[2]))
    except (OSError, ValueError, StopIteration, zlib.error) as err:
        print(f"FOUT {sys.argv[1]}: {err}")
        sys.exit(1)
