#!/usr/bin/env python3
"""BF5d: replace the row-level callback tables with direct calls.

The three row-contract modules (operator review, scheduler handoff, handoff source review) lived in
orbital_review and received every helper from orbital_replanning as keyword lists of captures
(`call(issues, callbacks, :name, args)`). They have exactly one caller each (replanning `Checks`),
so they move into orbital_replanning (`Orbital.Replanning.Contracts.*`) where every helper is
callable directly. This script resolves each callback name to its capture and rewrites the call
sites. Run from the repo root, after `git mv`-ing the three files (done by this script)."""
import re, subprocess, sys

REV = "packages/orbital_review/lib/orbital/review/contracts/"
REP = "packages/orbital_replanning/lib/orbital/replanning/"
MANIFEST_CHECKS = REP + "handoff_manifest/manifest_spec/checks.ex"
PACKAGE_CHECKS = REP + "operator_review/package_spec/checks.ex"
ENTRY = re.compile(r"(\w+):\s+(&[A-Za-z_.0-9]+/\d+|fetch!\(local, :(\w+)\))")

def read(p): return open(p).read()

def table(text, start_pat):
    """Entries of the keyword list opened right after `start_pat` (a `build(` call)."""
    m = re.search(start_pat, text)
    i, depth = m.end(), 1
    while depth:
        depth += (text[i] == "(") - (text[i] == ")")
        i += 1
    return text[m.end():i - 1]

def entries(body):
    return {m.group(1): (m.group(2), m.group(3)) for m in ENTRY.finditer(body)}

def aliases(text):
    out = {}
    for m in re.finditer(r"^\s*alias ([\w.]+)(?:, as: (\w+))?$", text, re.M):
        out[m.group(2) or m.group(1).split(".")[-1]] = m.group(1)
    for m in re.finditer(r"^\s*alias ([\w.]+)\.\{([^}]*)\}", text, re.M):
        for n in m.group(2).split(","):
            out[n.strip()] = m.group(1) + "." + n.strip()
    return out

def expand(cap, al, own):
    body = cap[1:]
    fun = re.match(r"([\w.]+)/(\d+)$", body)
    path, arity = fun.group(1), fun.group(2)
    if "." not in path:
        path = own + "." + path
    else:
        head, rest = path.split(".", 1)
        if head in al:
            path = al[head] + "." + rest
    mod, name = path.rsplit(".", 1)
    return mod, name, int(arity)

def resolve(callbacks_text, local_text, al, own):
    base = entries(callbacks_text.split("def build(local) when is_list(local) do", 1)[1])
    local = entries(local_text)
    out = {}
    for name, (cap, fetch) in base.items():
        if fetch:
            cap = local[fetch][0]
        out[name] = expand(cap, al, own)
    return out

def build_maps():
    mch, pch = read(MANIFEST_CHECKS), read(PACKAGE_CHECKS)
    mal = aliases(mch)
    mown, pown = "Orbital.Replanning.HandoffManifest.ManifestSpec.Checks", "Orbital.Replanning.OperatorReview.PackageSpec.Checks"
    maps = {}
    maps["operator_review_row_contracts"] = resolve(
        read(REP + "contracts/operator_review_row_callbacks.ex"),
        table(pch, r"OperatorReviewRowCallbacks\.build\("), {}, pown)
    sh = resolve(read(REV + "scheduler_handoff_row_callbacks.ex"),
                 table(mch, r"SchedulerHandoffRowCallbacks\.build\("), mal, mown)
    sh.update(resolve(read(REP + "contracts/scheduler_handoff_row_handoff_callbacks.ex"),
                      table(mch, r"SchedulerHandoffRowHandoffCallbacks\.build\("), mal, mown))
    maps["scheduler_handoff_row_contracts"] = sh
    maps["scheduler_handoff_source_review_row_contracts"] = resolve(
        read(REP + "contracts/scheduler_handoff_source_review_row_callbacks.ex"),
        table(mch, r"SchedulerHandoffSourceReviewRowCallbacks\.build\("), mal, mown)
    return maps

def find_close(s, i, open_c, close_c):
    depth, n = 1, len(s)
    while depth:
        c = s[i]
        if c == '"':
            i += 1
            while s[i] != '"':
                i += 2 if s[i] == "\\" else 1
        else:
            depth += (c == open_c) - (c == close_c)
        i += 1
    return i

def rewrite(src, mapping, used):
    def mf(name):
        mod, fun, ar = mapping[name]
        used.add(mod)
        return mod, fun, ar
    pat = re.compile(r"call\(\s*callbacks,\s*:(\w+),\s*\[")
    while True:
        m = pat.search(src)
        if not m: break
        mod, fun, _ = mf(m.group(1))
        end_list = find_close(src, m.end(), "[", "]")
        inner = src[m.end():end_list - 1]
        close = re.compile(r"\s*\)").match(src, end_list)
        src = src[:m.start()] + f"{mod}.{fun}({inner})" + src[close.end():]
    def cap(m):
        mod, fun, ar = mf(m.group(1))
        return f"&{mod}.{fun}/{ar}"
    src = re.sub(r"require_callback\(callbacks, :(\w+)\)", cap, src)
    return src

def strip_params(src):
    src = re.sub(r"\n\s*defp call\(issues, callbacks, name, args\) do\n.*?\n  end\n", "\n", src, flags=re.S)
    src = re.sub(r"\n\s*defp require_callback\(callbacks, name\)[^\n]*\n(?:    [^\n]*\n  end\n)?", "\n", src)
    src = re.sub(r"\s*when is_list\(callbacks\) do", " do", src)
    src = re.sub(r"\band is_list\(callbacks\)", "", src)
    src = re.sub(r"is_list\(callbacks\) and ", "", src)
    src = re.sub(r",\s*_?callbacks(?=\s*\))", "", src)
    src = re.sub(r"(?<=\()\s*_?callbacks,\s*", "", src)
    return src

def add_aliases(src, used, own):
    lasts = {}
    for m in used:
        lasts.setdefault(m.split(".")[-1], set()).add(m)
    existing = aliases(src)
    lines, mapping = [], {}
    for last, mods in sorted(lasts.items()):
        if len(mods) == 1 and last not in existing:
            mod = next(iter(mods))
            if mod != own:
                lines.append(f"  alias {mod}\n"); mapping[mod] = last
    for mod, last in mapping.items():
        src = re.sub(r"(?<![\w.])%s\." % re.escape(mod), last + ".", src)
        src = re.sub(r"&%s\." % re.escape(mod), "&" + last + ".", src)
    return src.replace("  @moduledoc false\n", "  @moduledoc false\n\n" + "".join(lines), 1)

def main():
    maps = build_maps()
    for base, mapping in maps.items():
        src_path = REV + base + ".ex"
        dst_path = REP + "contracts/" + base + ".ex"
        subprocess.check_call(["git", "mv", src_path, dst_path])
        src = read(dst_path)
        src = src.replace("Orbital.Review.Contracts.", "Orbital.Replanning.Contracts.", 1)
        used = set()
        src = rewrite(src, mapping, used)
        src = strip_params(src)
        own = re.search(r"defmodule ([\w.]+)", src).group(1)
        src = add_aliases(src, used, own)
        open(dst_path, "w").write(src)
        print(base, len(mapping), "callbacks,", len(used), "modules")

main()
