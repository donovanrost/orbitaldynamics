"""Closed arm64 Darwin host image. Run from the crate directory."""
import re
import subprocess as sp
from pathlib import Path
from tempfile import TemporaryDirectory


def run(*args):
    return sp.check_output(args, text=True)


def audit(image):
    assert not run("nm", "-u", image).strip()
    sizes = run("size", "-m", image)
    print(sizes)
    size = sum(map(int, re.findall(r"Section \S+: (\d+)", sizes)))
    assert 0 < size <= 32768
    symbols, code, owners, fp = {}, {}, {}, set()
    for line in run("otool", "-tvV", image).splitlines()[2:]:
        if line.endswith(":"):
            name = line[:-1]
            symbols[name] = None
            continue
        address, op, *rest = line.split("\t")
        pc = int(address, 16)
        if symbols[name] is None:
            symbols[name] = pc
        owners[pc] = name
        args = " ".join(rest).split(";", 1)[0].strip()
        code[pc] = op, args
        if op.startswith("f"):
            fp.add(op.split(".")[0])
        assert not op.startswith(("br", "blr", "retaa", "retab")), line
    print("FP", sorted(fp))
    assert "fsqrt" in fp and fp <= set("fabs fadd fccmp fcmgt fnmul fcmp fcsel fdiv fmaxnm fmaxnmp fminnm fmov fmul fneg fsqrt fsub".split())
    frames = {}
    calls = {}

    # Traverse each function at constant SP depth per basic-block entrance.
    for name, entry in symbols.items():
        work = [(entry, 0)]
        depths = {}
        calls[name] = set()
        frame = 0
        while work:
            pc, depth = work.pop()
            assert owners[pc] == name
            if pc in depths:
                assert depths[pc] == depth
                continue
            depths[pc] = depth
            op, args = code[pc]
            if re.match(r"w?sp,", args):
                assert op in ("sub", "add") and re.fullmatch(r"sp, sp, #0x[0-9a-f]+", args), args
                depth += (1 if op == "sub" else -1) * int(args.split("#")[1], 0)
            elif "[sp" in args:
                if "]!" in args or "]," in args:
                    assert re.search(r"\[sp, #-0x[0-9a-f]+\]!$|\[sp\], #0x[0-9a-f]+$", args), args
                    depth -= int(args.split("#")[1].rstrip("]!"), 0)
                else:
                    # Reject below-SP accesses (no Darwin red zone assumed).
                    assert re.search(r"\[sp(, #0x[0-9a-f]+)?\]$", args), args
            elif re.search(r"\bw?sp\b", args):
                assert op in ("add", "mov") and "-" not in args, args
            assert depth >= 0
            frame = max(frame, depth)
            if op == "ret":
                assert depth == 0
                continue
            if op == "bl":
                assert args in symbols, args
                calls[name].add(args)
            if op.startswith("b.") or op in ("b", "cbz", "cbnz", "tbz", "tbnz"):
                work.append((int(args.split(", ")[-1], 16), depth))
                if op == "b":
                    continue
            work.append((pc + 4, depth))
        frames[name] = frame
        print(name, frame, "calls", sorted(calls[name]))

    def bound(name):
        depth, path = max((bound(child) for child in calls[name]), default=(0, []))
        return frames[name] + depth, [name] + path

    print("query stack", bound("_query"))
    assert bound("_query")[0] <= 512
    worst = max(bound("_start"), bound("_tick"), bound("_query"))
    print("sections", size, "red zone unused, stack", worst)
    assert worst[0] <= 2048


with TemporaryDirectory() as tmp:
    lib = Path(tmp) / "libnavigation.rlib"
    image = Path(tmp) / "nav.dylib"
    flags = ["rustc", "--edition=2024", "-Copt-level=3", "-Cpanic=abort"]
    tag = Path(tmp) / "liborbital_foundation_estimate_tag.rlib"
    run(*flags, "--crate-type=rlib", "--crate-name=orbital_foundation_estimate_tag",
        "../../../orbital_foundation/native/estimate_tag/src/lib.rs", "-o", tag)
    flags.extend(["-L", tmp, "--extern", f"orbital_foundation_estimate_tag={tag}"])
    run(*flags, "--crate-type=rlib", "--crate-name=orbital_estimation_navigation",
        "src/lib.rs", "-o", lib)
    link = flags + ["-Clto=fat", "-lSystem", "--crate-type=cdylib", "--extern",
                    f"orbital_estimation_navigation={lib}", "dev/probe.rs", "-o", image]
    negative = sp.run(link + ["--cfg", "trap"], capture_output=True)
    assert negative.returncode and b"panic_in_navigation" in negative.stderr
    run(*link)
    audit(image)
    link.extend(["--cfg", "augmented"])
    negative = sp.run(link + ["--cfg", "trap"], capture_output=True)
    assert negative.returncode and b"panic_in_navigation" in negative.stderr
    run(*link)
    audit(image)
