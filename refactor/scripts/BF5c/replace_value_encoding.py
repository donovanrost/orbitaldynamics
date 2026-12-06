#!/usr/bin/env python3
"""BF5c: replace Orbital.CampaignEvidence.CandidateRefresh.ValueEncoding calls by Orbital.Artifact.Encoding.

Run from the repo root (or a worktree root). Functions with an exact Artifact.Encoding counterpart are
rewritten; `normalized_token` and `encode_value_preserving_lists` stay on the (reduced) ValueEncoding.
"""
import re, subprocess, sys, pathlib
root = pathlib.Path(__file__).resolve().parents[3]
MAP = {
    "stable_id_or_nil": "stable_id_or_nil",
    "numeric_value": "numeric_or_nil",
    "compact_nil_values": "compact_map",
    "stringify_keys": "stringify_keys",
    "encode_value": "encode_value",
    "stringify_keys_preserving_lists": "stringify_keys",
}
files = subprocess.check_output(
    ["grep", "-rl", "ValueEncoding", "packages/orbital_campaign/lib", "packages/orbital_campaign/test",
     "packages/orbital_campaign_evidence/lib", "packages/orbital_campaign_evidence/test"],
    cwd=root, text=True).split()
for f in files:
    if f.endswith("candidate_refresh/value_encoding.ex"):
        continue
    p = root / f
    s = p.read_text()
    o = s
    def sub(m):
        fn = m.group(1)
        return "Encoding." + MAP[fn] if fn in MAP else m.group(0)
    s = re.sub(r"\bValueEncoding\.([a-z_]+)", sub, s)
    if s == o:
        continue
    uses_new = re.search(r"(?<![\w.])Encoding\.", s) is not None
    still_old = re.search(r"\bValueEncoding\.", s) is not None
    if uses_new and not re.search(r"alias Orbital\.Artifact\.Encoding\b", s) and not re.search(r"Artifact\.\{[^}]*\bEncoding\b", s):
        if re.search(r"alias [\w.]*\bEncoding\b(?!\.)", s):
            print("ALIAS CLASH", f)
        # insert before first alias line
        m = re.search(r"^(\s*)alias ", s, re.M)
        if m:
            s = s[:m.start()] + m.group(1) + "alias Orbital.Artifact.Encoding\n" + s[m.start():]
        else:
            m = re.search(r"^(\s*)defmodule .* do\n(\s*@moduledoc .*\n)?", s, re.M)
            print("NO ALIAS LINE", f)
    p.write_text(s)
    if not still_old:
        print("check ValueEncoding alias unused:", f)
