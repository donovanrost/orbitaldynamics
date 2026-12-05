#!/usr/bin/env python3 -I
"""C7: repoint orbital_dynamics tests from Validation.{reference_fixture*,artifact_observations,
verify_reference_fixture} to Orbital.Evidence, and drop facade parity assertions.

Usage: repoint_tests.py <package dir>   (run from the repository root)
"""
import re, sys, pathlib

pkg = pathlib.Path(sys.argv[1])
FUNS = ["verify_reference_fixture", "artifact_observations", "reference_fixture_report",
        "reference_fixtures", "reference_fixture"]
call_re = re.compile(r"\bValidation\.(" + "|".join(FUNS) + r")\(")

def balanced_end(text, open_idx):
    depth = 0
    i = open_idx
    in_str = False
    while i < len(text):
        c = text[i]
        if in_str:
            if c == "\\": i += 1
            elif c == '"': in_str = False
        else:
            if c == '"': in_str = True
            elif c in "([{": depth += 1
            elif c in ")]}":
                depth -= 1
                if depth == 0: return i
        i += 1
    raise ValueError("unbalanced")

def drop_parity(text):
    # assert OrbitalDynamics.validation_artifact_observations(...) == Validation.artifact_observations(...)
    pat = re.compile(r"[ \t]*assert OrbitalDynamics\.validation_artifact_observations\(")
    while True:
        m = pat.search(text)
        if not m: return text
        start = m.start()
        open_idx = m.end() - 1
        end = balanced_end(text, open_idx)
        rest = re.compile(r"\s*==\s*Validation\.artifact_observations\(").match(text, end + 1)
        if rest:
            end2 = balanced_end(text, rest.end() - 1)
        else:
            rest = re.compile(r"\s*==\s*[a-z_][a-z_0-9]*").match(text, end + 1)
            if not rest:
                raise ValueError("unexpected parity form near: " + text[start:start+160])
            end2 = rest.end() - 1
        # swallow trailing newline and one following blank line
        stop = end2 + 1
        if text[stop:stop+1] == "\n": stop += 1
        if text[stop:stop+1] == "\n": stop += 1
        text = text[:start] + text[stop:]

def fix_alias(text):
    # remove `Validation` from alias groups when no `Validation.<function>(` call remains
    if re.search(r"\bValidation\.[a-z_]+[?!]?\(", text):
        return text
    def group(m):
        names = [n.strip() for n in m.group(1).split(",") if n.strip()]
        names = [n for n in names if n != "Validation"]
        if not names: return ""
        if len(names) == 1: return f"  alias OrbitalDynamics.{names[0]}\n"
        return "  alias OrbitalDynamics.{" + ", ".join(names) + "}\n"
    text = re.sub(r"  alias OrbitalDynamics\.\{([^}]*\bValidation\b[^}]*)\}\n", group, text)
    text = re.sub(r"  alias OrbitalDynamics\.Validation\n", "", text)
    return text

changed = []
for f in sorted(list((pkg / "test").rglob("*.ex")) + list((pkg / "test").rglob("*.exs"))):
    text = f.read_text()
    if not (call_re.search(text) or "validation_artifact_observations" in text):
        continue
    new = drop_parity(text)
    new = call_re.sub(lambda m: "Evidence." + m.group(1) + "(", new)
    new = fix_alias(new)
    if "Evidence." in new and not re.search(r"alias Orbital\.Evidence\b", new):
        # insert alias after the `use ExUnit.Case` line or the defmodule line
        m = re.search(r"(  use ExUnit\.Case[^\n]*\n)", new) or re.search(r"(defmodule [^\n]* do\n)", new)
        new = new[:m.end()] + ("\n" if "use ExUnit" in m.group(1) else "") + "  alias Orbital.Evidence\n" + new[m.end():]
    if new != text:
        f.write_text(new)
        changed.append(str(f))
print(len(changed), "files changed")
