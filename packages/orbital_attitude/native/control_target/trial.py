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


def calls(assembly):
    # Include direct tail transfers between functions. Intra-function labels
    # and returns are not calls. Keep the disassembly for manual inspection.
    edges = defaultdict(set)
    for line in assembly.splitlines():
        head = re.match(r"^[0-9a-f]+ <(.+)>:", line)
        if head:
            owner = head[1]
        branch = re.search(r"\s(?:bl|b(?:\.w)?)\s+0x[\da-f]+ <([^+>]+)", line)
        if branch and (branch[1] != owner or "\tbl\t" in line):
            edges[owner].add(branch[1])
    seen = set()

    def visit(node, path):
        require(node not in path, f"recursive call {path} -> {node}")
        if node not in seen:
            seen.add(node)
            for child in edges[node]:
                visit(child, path + [node])

    visit("tick", [])
    require(edges["tick"], "tick calls not found")
    print("tick direct graph:", len(seen), "functions")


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
        env["RUSTFLAGS"] = "-Cllvm-args=-stack-size-section" + (" -Ctarget-cpu=cortex-m7" if cpu == "m7" else "")
        subprocess.run(["cargo", "build", "--release", "--locked", "--offline", "--target", TARGET,
                        "--target-dir", dest], env=env, check=True)
        image = dest / TARGET / "release/control_target"
        audit(image, cpu == "m7", probe)
        if not probe:
            run(image, board)
