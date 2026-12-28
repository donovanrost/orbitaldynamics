#!/usr/bin/env python3
"""Build isolated controller and replay ELFs. Audit both, run only the replay."""
from collections import defaultdict
from math import ceil
import os
from pathlib import Path
import re
import subprocess

ROOT = Path(__file__).resolve().parent
TARGET = "thumbv7em-none-eabihf"
OUT = ROOT.parents[1] / "_build/cargo/target-trial"
os.chdir(ROOT)


def output(*cmd):
    return subprocess.check_output(cmd, text=True).strip()


def require(ok, message):
    if not ok:
        raise SystemExit(message)


HOST = output("rustc", "-vV").split("host: ")[1].splitlines()[0]
BIN = Path(output("rustc", "--print", "sysroot")) / "lib/rustlib" / HOST / "bin"


def stack_delta(op, args):
    """Recognize only the stack operations seen on the audited Thumb builds."""
    if op in ("push", "vpush", "pop", "vpop"):
        regs = args.strip("{}").split(", ")
        require(all(re.fullmatch(r"r\d+|d\d+|lr|pc", r) for r in regs), args)
        size = sum(8 if r.startswith("d") else 4 for r in regs)
        return size if op.endswith("push") else -size
    if op in ("add", "sub") and args.startswith("sp, #"):
        return int(args[5:], 0) * (1 if op == "sub" else -1)
    if (op, args) == ("str", "r11, [sp, #-4]!"):
        return 4
    if (op, args) == ("ldr", "r11, [sp], #4"):
        return -4
    if re.search(r"\bsp\b", args):
        address = op in ("mov", "add") and re.fullmatch(r"r\d+, sp(?:, #\w+)?", args)
        slot = re.fullmatch(r"[^\[]+\[sp(?:, #\w+)?\]", args)
        require(address or (slot and not re.search(r"\bsp\b", args.split("[")[0])),
                f"unknown stack operation: {op} {args}")
    return 0


def calls(assembly):
    # Follow both successors of conditional branches. Require identical SP
    # depths at joins, including back edges. Only external entry points may
    # be called, and a tail transfer must have restored the incoming SP.
    # The shared crate forbids unsafe code. Keep the exported tick wrapper
    # free of inline assembly too. Runtime assembly is outside this graph.
    wrapper = (ROOT / "src/runtime.rs").read_text().split("pub fn tick", 1)[1]
    require("asm!" not in wrapper and "unsafe" not in wrapper, "inspect tick wrapper")
    code, roots, following = {}, {}, {}
    previous = None
    for line in assembly.splitlines():
        head = re.match(r"^([0-9a-f]+) <(.+)>:", line)
        if head:
            owner = head[2]
            roots[owner] = int(head[1], 16)
            previous = None
        ins = re.match(r"^\s*([0-9a-f]+):\s+(\S+)\s*(.*)", line)
        if ins:
            addr = int(ins[1], 16)
            code[addr] = owner, ins[2].removesuffix(".w"), ins[3].split("@")[0].strip()
            following[previous] = addr
            previous = addr
    bound = {}

    def visit(name, path):
        require(name not in path, f"recursive call {path} -> {name}")
        if name in bound:
            return bound[name]
        peak = 0
        depths = {}
        work = [(roots[name], 0)]
        while work:
            addr, depth = work.pop()
            if addr in depths:
                require(depths[addr] == depth, f"inconsistent depth at {addr:x}")
                continue
            depths[addr] = depth
            owner, op, args = code[addr]
            require(owner == name and op not in ("<unknown>", "blx", "tbh", "tbb", "bkpt")
                    and not op.startswith("."), f"inspect {addr:x} {op} {args}")
            if op == "poplo":
                work.append((following[addr], depth))
                op = "pop"
            require(not op.startswith(("push", "vpush", "pop", "vpop")) or
                    op in ("push", "vpush", "pop", "vpop"), f"inspect {op}")
            depth += stack_delta(op, args)
            require(depth >= 0, f"negative depth at {addr:x}")
            peak = max(peak, depth)
            if op == "pop" and "pc" in args:
                # The saved link register is the highest word in the frame.
                first = code[roots[name]]
                require(depth == 0 and first[1] == "push" and
                        first[2].endswith("lr}") and first[2].replace("lr}", "pc}") == args, f"unexpected return at {addr:x}")
                continue
            if op == "bx":
                require(args == "lr" and depth == 0, f"indirect branch at {addr:x}")
                continue
            require(not re.search(r"\bpc\b", args.replace("[pc,", "[")), f"PC write at {addr:x}")
            if re.fullmatch(r"bl|cbn?z|b(?:eq|ne|cs|hs|cc|lo|mi|pl|vs|vc|hi|ls|ge|lt|gt|le|al)?", op):
                target = int(re.search(r"0x[0-9a-f]+", args)[0], 16)
                child = code[target][0]
                if child != name or op == "bl":
                    require(target == roots[child] and (op == "bl" or depth == 0),
                            f"nonstandard transfer at {addr:x}")
                    peak = max(peak, depth + visit(child, path + [name]))
                else:
                    work.append((target, depth))
                if op in ("b", "bal"):
                    continue
            work.append((following[addr], depth))
        bound[name] = peak
        return peak

    size = visit("tick", [])
    require(len(bound) > 1 and size <= 2048, "check tick graph and stack")
    print("tick direct graph:", len(bound), "functions, stack bytes", size)


def audit(elf, dp, probe):
    symbols = output(BIN / "llvm-nm", "-C", elf)
    require(not re.search(r"__rust_.*alloc|\balloc::|panic|rust_begin_unwind|\bmalloc\b|\bfree\b", symbols),
            "allocator or panic symbol")
    require(" T tick" in symbols and (" T configure" in symbols if probe else " T reset" in symbols),
            "missing audit root")
    print("\n".join(s for s in symbols.splitlines() if "__aeabi" in s or "compiler_builtins" in s))
    print("ELF bytes", elf.stat().st_size)
    sizes = output(BIN / "llvm-size", "-A", elf)
    print(sizes)
    sections = {k: int(v) for k, v in re.findall(r"^(\.\S+)\s+(\d+)", sizes, re.M)}
    if probe:
        require(sections[".text"] + sections.get(".rodata", 0) <= 32768, "controller ROM goal exceeded")
    assembly = output(BIN / "llvm-objdump", "-d", "--no-show-raw-insn", "--mcpu=cortex-m7" if dp else "--mcpu=cortex-m4", elf)
    elf.with_suffix(".asm").write_text(assembly)
    require(not re.search(r"\bblx\b|\bbx\s+(?!lr)\w+|\bvfn?m[as]\.f64", assembly), "inspect branch or FMA")
    require(("vdiv.f64" in assembly) == dp and ("__aeabi_ddiv" in symbols) != dp, "unexpected FP profile")
    calls(assembly)
    print(output(BIN / "llvm-readobj", "--stack-sizes", elf))


def run(elf, board):
    result = subprocess.run(["qemu-system-arm", "-M", board, "-nographic", "-monitor", "none",
                             "-serial", "none", "-semihosting-config", "enable=on,target=native",
                             "-icount", "shift=5", "-kernel", elf],
                            stdout=subprocess.PIPE, stderr=subprocess.STDOUT, text=True, timeout=60)
    elf.with_suffix(".log").write_text(result.stdout)
    require(result.returncode == 0, result.stdout[-500:])
    records = defaultdict(list)
    for line in result.stdout.splitlines():
        require(re.fullmatch(r".[0-9a-f]{24}", line), line)
        records[line[0]].append(tuple(int(line[i:i+8], 16) for i in (1, 9, 17)))
    (mvfr0, mvfr1, fpscr), = records.pop("F")
    (nops, reads, _), = records.pop("C")
    (data, held, stage), = records.pop("S")
    (total, misses, caller), = records.pop("Z")
    print("MVFR0/1 FPSCR", hex(mvfr0), hex(mvfr1), hex(fpscr), "timer", nops, reads)
    print("data held stage caller total_stack misses", data, held, stage, caller, total, misses)
    require(((mvfr0 >> 8) & 15) == (2 if board == "mps2-an500" else 0), "check MVFR0")
    require(817 <= nops <= 824 and reads <= 4, "check timer calibration")
    require(data <= 8192 and misses == 4 and total < 65536, "check budgets")
    counts = dict(G=51, A=301, I=81, D=4) | dict.fromkeys("1348", 63)
    require({k: len(v) for k, v in records.items()} == counts, "incomplete run")
    for tag, rows in records.items():
        times = sorted(t * 1.25 for t, _, _ in rows)
        require(times[0] > 1.25 if tag == "D" else times[-1] <= 300000, "deadline mismatch")
        stack = max(r[1] for r in rows)
        require(tag == "I" or stack <= 2048, "tick stack goal exceeded")
        print(tag, len(rows), times[0], *(times[ceil(len(rows)*q)-1] for q in (.5, .99, 1)),
              "incremental stack", stack, "outer", max(r[2] for r in rows))


print(output("rustc", "-V"), output("qemu-system-arm", "--version").splitlines()[0])
for cpu, board in [("m7", "mps2-an500"), ("m4", "mps2-an386")]:
    for probe in (True, False):
        dest = OUT / cpu / ("probe" if probe else "replay")
        env = os.environ.copy()
        env.pop("TICK_PROBE", None)
        if probe:
            env["TICK_PROBE"] = "1"
        env["RUSTFLAGS"] = "-Ctarget-cpu=cortex-m7" if cpu == "m7" else ""
        subprocess.run(["cargo", "build", "--release", "--locked", "--offline", "--target", TARGET,
                        "--target-dir", dest], env=env, check=True)
        image = dest / TARGET / "release/control_target"
        audit(image, cpu == "m7", probe)
        if not probe:
            run(image, board)
