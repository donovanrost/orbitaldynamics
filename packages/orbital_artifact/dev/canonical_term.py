"""Independent orbital.term.v1 encoder and golden vector generator."""
import argparse
import hashlib
import json
import math
import struct
from dataclasses import dataclass
from pathlib import Path


@dataclass(frozen=True)
class Atom:
    name: str


@dataclass(frozen=True)
class Map:
    pairs: list


def size(n):
    return n.to_bytes(8, "big")


def encode(x):
    if x is None or isinstance(x, bool):
        return encode(Atom("nil" if x is None else str(x).lower()))
    if isinstance(x, int):
        b = abs(x).to_bytes(max(1, (x.bit_length() + 7) // 8), "big")
        return b"i" + bytes([x < 0]) + size(len(b)) + b
    if isinstance(x, float):
        if not math.isfinite(x):
            raise ValueError("non-finite float")
        return b"f" + struct.pack(">d", x)
    if isinstance(x, (Atom, str, bytes)):
        tag, b = (b"a", x.name) if isinstance(x, Atom) else (b"b", x)
        if isinstance(b, str):
            b = b.encode("utf-8")
        return tag + size(len(b)) + b
    if isinstance(x, (list, tuple)):
        tag = b"t" if isinstance(x, tuple) else b"l"
        return tag + size(len(x)) + b"".join(map(encode, x))
    if isinstance(x, Map):
        rows = sorted((encode(k), encode(v)) for k, v in x.pairs)
        if len({k for k, _ in rows}) != len(rows):
            raise ValueError("duplicate map key")
        return b"m" + size(len(rows)) + b"".join(k + v for k, v in rows)
    raise TypeError(type(x))


def typed(x):
    if isinstance(x, Map):
        return {"map": [[typed(k), typed(v)] for k, v in x.pairs]}
    if isinstance(x, Atom):
        return {"atom": x.name}
    if isinstance(x, tuple):
        return {"tuple": list(map(typed, x))}
    if isinstance(x, list):
        return list(map(typed, x))
    if isinstance(x, bytes):
        return {"bytes": x.hex()}
    if isinstance(x, float):
        return {"float": struct.pack(">d", x).hex()}
    if type(x) is int:
        return {"integer": str(x)}
    return x


def record(name, **fields):
    return Map([(Atom("__struct__"), Atom("Elixir." + name))] +
               [(Atom(k), v) for k, v in fields.items()])


def cases():
    yield from [0, -1, 1, 2**64, -(2**300 + 3)]
    for sign in (-1, 1):
        for offset in (-1, 0, 1):
            yield sign * 2**63 + offset
    yield from [0.0, -0.0, 1.0, 5e-324, 1.7976931348623157e308, b"", b"\xff\x00",
                "λ", Atom("λ"), True, False, None, [], (), Map([]), [(1, [b"a"])],
                [(Atom("key"), 1), (Atom("key"), 2)]]
    yield Map([(k, i) for i, k in enumerate([True, 1, 1.0, -0.0, 0.0, "a", Atom("a"), (), [1]])])
    yield Map([(k, -k) for k in range(40, -1, -1)])
    # Table, source-objective and physical replay preimages.
    yield (((Atom("ok"), (120.0, 115.0, (4, 2, 2, 2, 2, 2.0, 2.0))),), [], "a" * 64)
    yield ("$.activities", Map([("id", "downlink")]), 3, "constraint")
    yield Map([("activities", [Map([("start", -0.0)])]), ("resources", Atom("null"))])
    date = dict(calendar=Atom("Elixir.Calendar.ISO"), year=2024, month=2, day=29)
    yield record("Date", **date)
    yield record("Example", value=record("Date", **date))
    for us in [(0, 0), (0, 3), (123456, 6)]:
        time = dict(hour=12, minute=34, second=56, microsecond=us)
        yield record("Time", calendar=date["calendar"], **time)
        yield record("NaiveDateTime", **date, **time)
        yield record("DateTime", **date, **time, utc_offset=0, std_offset=0,
                     time_zone="Etc/UTC", zone_abbr="UTC")
        yield record("DateTime", **date, **time, utc_offset=3600, std_offset=0,
                     time_zone="Europe/Paris", zone_abbr="CET")


def main():
    parser = argparse.ArgumentParser()
    mode = parser.add_mutually_exclusive_group(required=True)
    mode.add_argument("--generate", action="store_true")
    mode.add_argument("--check", action="store_true")
    args = parser.parse_args()
    for bad in [math.nan, math.inf, -math.inf, Map([("a", 1), (b"a", 2)])]:
        try:
            encode(bad)
        except ValueError:
            continue
        raise AssertionError("accepted invalid input")
    rows = []
    for value in cases():
        wire = encode(value)
        rows.append(dict(input=typed(value), encoding_hex=wire.hex(),
                         sha256=hashlib.sha256(b"orbital.term.v1\0" + wire).hexdigest()))
    path = Path(__file__).with_name("canonical_term.json")
    data = json.dumps(rows, indent=2) + "\n"
    if args.generate:
        path.write_text(data, encoding="utf-8")
    elif data != path.read_text(encoding="utf-8"):
        raise SystemExit("canonical vectors differ")
    print(f"{len(rows)} vectors, 4 rejection cases OK")


if __name__ == "__main__":
    main()
