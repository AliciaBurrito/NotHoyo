"""Makes and reads LevelDB folders like the one HoYoPlay keeps its web storage in, for
tests/hypstore.sh. It's written apart from hypstore.c, so the two check each other.

  leveldb.py make <folder> <json> [--latin1] [--table] [--damaged] [--big] [--older <json>] [--cut]
  leveldb.py read <folder>    prints the newest value of HoYoPlay's DX12 item, as text
"""

import os
import struct
import sys

BLOCK = 32768
KEY = b"_https://launcher.hoyoverse.com\x00\x01gameDXLaunchConfigByBiz"


def crc32c(data):
    crc = 0xFFFFFFFF
    for b in data:
        crc ^= b
        for _ in range(8):
            crc = (crc >> 1) ^ (0x82F63B78 if crc & 1 else 0)
    return crc ^ 0xFFFFFFFF


def masked(data):
    c = crc32c(data)
    return (((c >> 15) | (c << 17)) + 0xA282EAD8) & 0xFFFFFFFF


def varint(n):
    out = bytearray()
    while n >= 0x80:
        out.append(n & 0x7F | 0x80)
        n >>= 7
    out.append(n)
    return bytes(out)


def read_varint(data, i):
    n = shift = 0
    while True:
        b = data[i]
        i += 1
        n |= (b & 0x7F) << shift
        if b < 0x80:
            return n, i
        shift += 7


def log_records(records):
    """LevelDB's log format: each record split into fragments that never cross a block."""
    out = bytearray()
    for rec in records:
        first = True
        while first or rec:
            room = BLOCK - len(out) % BLOCK
            if room < 7:
                out += b"\x00" * room
                continue
            frag, rec = rec[: room - 7], rec[room - 7 :]
            kind = (1 if not rec else 2) if first else (4 if not rec else 3)
            out += struct.pack("<IHB", masked(bytes([kind]) + frag), len(frag), kind) + frag
            first = False
    return bytes(out)


def value(text, latin1):
    return b"\x01" + text.encode("latin-1") if latin1 else b"\x00" + text.encode("utf-16-le")


def batch(seq, puts):
    out = struct.pack("<QI", seq, len(puts))
    for k, v in puts:
        out += b"\x01" + varint(len(k)) + k + varint(len(v)) + v
    return out


def table(key, seq, val, damaged=False):
    """A table with one uncompressed data block holding one entry. Damaged, its index gives the
    block a size so big that adding to it wraps around."""
    ikey = key + struct.pack("<Q", seq << 8 | 1)

    def block(entries):
        body = b"".join(varint(0) + varint(len(k)) + varint(len(v)) + k + v for k, v in entries)
        body += struct.pack("<II", 0, 1)
        return body + b"\x00" + struct.pack("<I", masked(body + b"\x00"))

    data = block([(ikey, val)])
    size = (1 << 64) - 3 if damaged else len(data) - 5
    index = block([(ikey, varint(0) + varint(size))])
    meta = block([])
    meta_at = len(data)
    index_at = meta_at + len(meta)
    handles = varint(meta_at) + varint(len(meta) - 5) + varint(index_at) + varint(len(index) - 5)
    footer = handles.ljust(40, b"\x00") + struct.pack("<Q", 0xDB4775248B80FB57)
    return data + meta + index + footer, ikey


def make(folder, text, latin1=False, in_table=False, big=False, older=None, cut=False, damaged=False):
    os.makedirs(folder, exist_ok=True)
    seq = 1
    records = []
    edit = b"\x01" + varint(26) + b"leveldb.BytewiseComparator"
    if in_table:
        data, ikey = table(KEY, seq, value(text, latin1), damaged)
        with open(os.path.join(folder, "000005.ldb"), "wb") as f:
            f.write(data)
        edit += b"\x07" + varint(0) + varint(5) + varint(len(data))
        edit += varint(len(ikey)) + ikey + varint(len(ikey)) + ikey
        seq += 1
    edit += b"\x02" + varint(3) + b"\x03" + varint(6) + b"\x04" + varint(seq - 1)
    with open(os.path.join(folder, "MANIFEST-000001"), "wb") as f:
        f.write(log_records([edit]))
    with open(os.path.join(folder, "CURRENT"), "w") as f:
        f.write("MANIFEST-000001\n")

    if older is not None:
        records.append(batch(seq, [(KEY, value(older, latin1))]))
        seq += 1
    if big:
        # Something else in storage that spans a few blocks.
        records.append(batch(seq, [(b"_https://launcher.hoyoverse.com\x00\x01big", b"\x01" + b"x" * 80000)]))
        seq += 1
    if not in_table:
        records.append(batch(seq, [(KEY, value(text, latin1))]))
        seq += 1
    log = log_records(records)
    if cut:
        log += log_records([batch(seq, [(b"_x\x00\x01y", b"\x01z" * 100)])])[:-20]
    with open(os.path.join(folder, "000003.log"), "wb") as f:
        f.write(log)


def read(folder):
    """The newest put of the item in the log, checking every fragment's checksum."""
    with open(os.path.join(folder, "000003.log"), "rb") as f:
        data = f.read()
    i, rec, newest = 0, b"", None
    while i + 7 <= len(data):
        if BLOCK - i % BLOCK < 7:
            i += BLOCK - i % BLOCK
            continue
        crc, n, kind = struct.unpack_from("<IHB", data, i)
        if kind == 0 and n == 0:
            i += BLOCK - i % BLOCK
            continue
        frag = data[i + 7 : i + 7 + n]
        if len(frag) < n:
            break
        if masked(bytes([kind]) + frag) != crc:
            sys.exit("bad checksum at %d" % i)
        i += 7 + n
        rec = frag if kind in (1, 2) else rec + frag
        if kind not in (1, 4):
            continue
        seq, count = struct.unpack_from("<QI", rec)
        j = 12
        for _ in range(count):
            tag = rec[j]
            n, j = read_varint(rec, j + 1)
            k = rec[j : j + n]
            j += n
            if tag == 1:
                n, j = read_varint(rec, j)
                v = rec[j : j + n]
                j += n
                if k == KEY:
                    newest = v
    if newest is None:
        sys.exit("the item isn't in the log")
    print(newest[1:].decode("latin-1" if newest[0] == 1 else "utf-16-le"))


if __name__ == "__main__":
    args = sys.argv[1:]
    if args[:1] == ["make"] and len(args) >= 3:
        opts = args[3:]
        older = opts[opts.index("--older") + 1] if "--older" in opts else None
        make(args[1], args[2], "--latin1" in opts, "--table" in opts or "--damaged" in opts, "--big" in opts, older,
             "--cut" in opts, "--damaged" in opts)
    elif args[:1] == ["read"] and len(args) == 2:
        read(args[1])
    else:
        sys.exit(__doc__)
