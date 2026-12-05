"""Adopt Orbital.Artifact.Encoding in candidate_refresh/** in place of ValueEncoding duplicates."""
import re,glob
REPL={"stable_id_or_nil":"stable_id_or_nil","numeric_value":"numeric_or_nil","compact_nil_values":"compact_map"}
root="packages/orbital_dynamics/lib/orbital_dynamics/candidate_refresh"
for f in glob.glob(root+"/**/*.ex",recursive=True):
    if f.endswith("/value_encoding.ex"): continue
    s=o=open(f).read()
    for a,b in REPL.items(): s=s.replace("ValueEncoding."+a+"(","Encoding."+b+"(").replace("ValueEncoding."+a+"/","Encoding."+b+"/")
    if s==o: continue
    if "Encoding." in s and not re.search(r"alias Orbital\.Artifact\.Encoding\b|alias Orbital\.Artifact\.\{[^}]*\bEncoding\b",s):
        # insert alias after moduledoc / defmodule header
        m=re.search(r"(defmodule [^\n]+ do\n(?:  @moduledoc (?:false|\"\"\".*?\"\"\")\n)?)",s,re.S)
        s=s[:m.end()]+"\n  alias Orbital.Artifact.Encoding\n"+s[m.end():]
    if not re.search(r"ValueEncoding\.",s):
        s=re.sub(r"  alias OrbitalDynamics\.CandidateRefresh\.ValueEncoding\n","",s)
        s=re.sub(r",\s*ValueEncoding\b","",s); s=re.sub(r"\bValueEncoding,\s*","",s)
    open(f,"w").write(s)
