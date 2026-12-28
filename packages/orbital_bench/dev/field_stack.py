"""Inspect the linked arm64 Darwin recorder's portable step and host frames.

Sum entire caller frames, including at tail calls. Reject unknown calls.
Exclude panic paths and system memory primitives. This is a build-specific
inspection, independent of the closed navigation image's stricter audit.
"""
import re
import subprocess
import sys

functions = {}
body = []  # Some images start with padding before the first symbol.
for line in subprocess.check_output(["otool", "-tvV", sys.argv[1]], text=True).splitlines()[2:]:
    if line.endswith(":"):
        body = functions[line[:-1]] = []
    elif "\t" in line:
        _, op, *operands = line.split("\t")
        body.append((op, " ".join(operands)))


def frame(name):
    # Count every downward adjustment, including stack probes.
    size = 0
    probe = None
    for op, args in functions[name]:
        if op == "sub" and (limit := re.fullmatch(r"(x\d+), sp, #0x([0-9a-f]+), lsl #12", args)):
            probe = (limit[1], int(limit[2], 16))
        if op == "cmp" and args.startswith("sp,"):
            assert probe and args == "sp, " + probe[0]
            # The loop subtracts one page until reaching the fixed limit.
            size += (probe[1] - 1) * 4096
            probe = None
            continue
        if op == "sub" and args.startswith("sp,"):
            match = re.fullmatch(r"sp, sp, #0x([0-9a-f]+)(, lsl #12)?", args)
            assert match, args
            size += int(match[1], 16) << (12 if match[2] else 0)
        change = re.search(r"\[sp, #-0x(\w+)\]!|\[sp\], #-0x(\w+)", args)
        if change:
            size += int(change[1] or change[2], 16)
        if args.startswith("sp,"):
            assert op in ("sub", "add"), args
    return size


def depth(name):
    children = []
    for op, target in functions[name]:
        assert op not in ("blr", "br"), (name, target)
        if op not in ("bl", "b") or (op == "b" and target.startswith("0x")):
            continue
        if "orbital" in target:
            children.append(depth(target))
        else:
            assert any(s in target for s in (
                "panicking", "unwrap_failed", "slice_index_fail",
                "stub for: _memmove", "stub for: _memset_pattern16",
                "stub for: _memcpy", "stub for: _bzero", "stub for: _memcmp"
            )), target
    total, path = max(children, default=(0, []))
    return frame(name) + total, [(frame(name), name)] + path


def one(pattern):
    (name,) = [s for s in functions if re.search(pattern, s)]
    return name


if sys.argv[2:] == ["verified"]:
    for symbol in ["verified.*9calibrate", "verified12characterize$"]:
        print(symbol, "frame", frame(one(symbol)))
    sys.exit(0)

if sys.argv[2:] == ["matched"]:
    linked = depth(one("Candidate.*4stepB"))[0] + frame(one("Sensors5drive"))
    print("step with sensor playback", linked)
    assert linked <= 7680
    for symbol in ["Candidate.*4stepB", "tracking8evidence", "Filter.*4tickB", "PairMonitor4tick"]:
        total, path = depth(one(symbol))
        print(symbol, "linked", total)
        for size, name in path:
            print(size, name)
            assert size <= 8192
    assert frame(one("tracking8evidence")) <= 1024
    for symbol in ["Sensors5drive", "Sensors6replay", "Sensors6decode", "Candidate.*3newB"]:
        size = frame(one(symbol))
        print("host", symbol, size)
        assert size <= 8192
    sys.exit(0)


total, path = depth(one("6moving.*9Augmented.*4step"))
for row in path:
    print(*row)
driver = frame(one("FieldTape5drive"))
print("step", total, "with playback loop", total + driver)
assert total + driver <= 7680
for symbol, playback in [("11Observation.*4HostE4step", "4Tape5drive"),
                         ("6moving.*4HostE4step", "12drive_moving")]:
    total, path = depth(one(symbol))
    linked = total + frame(one(playback))
    print(symbol, "step", total, "with playback loop", linked)
    assert linked <= 7680
for symbol in ["13moving_replay$", "6moving.*9Augmented.*10configured", "10moving_row$"]:
    print("host", symbol, frame(one(symbol)))
