"""D3c3: replace the per-module candidate-refresh walkers of the operator review modules by
`@walk` data + `CandidateRefreshWalk.rows/3`.   usage: walkers.py [--apply]"""
import re, glob, sys, os
D = os.path.abspath(os.path.join(os.path.dirname(__file__), "../../../packages/orbital_dynamics/lib/orbital_dynamics/operator_review"))
W = r"\s*"
ENT_D = re.compile(r'\{"candidate_refresh\.([a-z_.]+)",\s*(?:artifact\["([a-z_]+)"\]|get_in\(artifact,\s*\[([^\]]*)\]\))\}')
ENT_R = re.compile(r'\{"#\{source\}\.([a-z_.]+)",\s*(?:artifact\["([a-z_]+)"\]|get_in\(artifact,\s*\[([^\]]*)\]\))\}')

def path_of(m):
    label, key, gi = m.groups()
    path = [key] if key else re.findall(r'"([a-z_]+)"', gi)
    return path if label == ".".join(path) else None

def entries(text, rx):
    out = []
    for m in rx.finditer(text):
        p = path_of(m)
        if p is None: return None
        out.append(p)
    return out if len(out) == len(re.findall(r"\{\"", text)) else None

def find(src, rx):
    m = re.search(rx, src, re.S)
    return m

def extract(src):
    cr = re.search(r"  def candidate_refresh_rows\((?:%\{\} = )?artifact\) do\n(\s*artifact = stringify_keys\(artifact\)\n\n)?\s*direct_rows =\n\s*\[(.*?)\]\n\s*\|> Enum\.flat_map\(fn \{source, (\w+)\} ->\n\s*(\w+)\(\3, source\)\n\s*end\)\n\n\s*direct_rows \+\+ candidate_refresh_result_artifact_rows\(artifact\)\n  end\n\n", src, re.S)
    if not cr: return None, "cr"
    stringify = bool(cr.group(1)); row_fn = cr.group(4)
    direct = entries(cr.group(2), ENT_D)
    if not direct: return None, "direct"
    rr = re.search(r"  defp candidate_refresh_result_artifact_rows\(artifact\) do\n\s*\[\n\s*\{\"candidate_refresh\.source_result_artifact\", artifact\[\"source_result_artifact\"\]\},\n\s*\{\"candidate_refresh\.result_artifact\", artifact\[\"result_artifact\"\]\}\n\s*\]\n\s*\|> Enum\.flat_map\(fn \{source, \w+\} ->\n\s*result_artifact_rows\(\w+, source\)\n\s*end\)\n  end\n\n", src, re.S)
    if not rr: return None, "rr"
    lst = re.search(r"  defp result_artifact_rows\(artifacts, source\) when is_list\(artifacts\) do\n\s*artifacts\n\s*\|> Enum\.with_index\(\)\n\s*\|> Enum\.flat_map\(fn \{artifact, index\} ->\n\s*result_artifact_rows\(artifact, \"#\{source\}\[#\{index\}\]\"\)\n\s*end\)\n  end\n\n", src, re.S)
    if not lst: return None, "list"
    con = re.search(r"  defp result_artifact_rows\(\s*%\{\"schema_contract\" => \"([a-z_.0-9]+)\"\} = (\w+),\s*source\s*\) do\n\s*ROWFN\(\2, source\)\n  end\n\n".replace("ROWFN", row_fn), src, re.S)
    mp = re.search(r"  defp result_artifact_rows\(%\{\} = artifact, source\) do\n\s*artifact = stringify_keys\(artifact\)\n\n\s*\[(.*?)\]\n\s*\|> Enum\.flat_map\(fn \{(\w+), (\w+)\} ->\n\s*ROWFN\(\3, \2\)\n\s*end\)\n  end\n\n".replace("ROWFN", row_fn), src, re.S)
    if not mp: return None, "map"
    keys = entries(mp.group(1), ENT_R)
    if not keys: return None, "keys"
    fb = re.search(r"  defp result_artifact_rows\(_artifact, _source\), do: \[\]\n", src)
    if not fb: return None, "fallback"
    return dict(stringify=stringify, row_fn=row_fn, direct=direct, contract=con.group(1) if con else None, keys=keys,
                spans=[cr, rr, lst, con, mp, fb]), None

def fmt_paths(paths):
    return ["[" + ", ".join('"%s"' % k for k in p) + "]" if len(p) > 1 else '"%s"' % p[0] for p in paths]

def render(spec):
    import textwrap
    def lst(name, paths):
        ps = ["~w(%s)" % " ".join(p) if False else "[" + ", ".join('"%s"' % k for k in p) + "]" for p in paths]
        return ps
    d = ", ".join(('["%s"]' % p[0]) if len(p) == 1 else "[" + ", ".join('"%s"' % k for k in p) + "]" for p in spec["direct"])
    k = ", ".join(('["%s"]' % p[0]) if len(p) == 1 else "[" + ", ".join('"%s"' % k for k in p) + "]" for p in spec["keys"])
    con = '"%s"' % spec["contract"] if spec["contract"] else "nil"
    return ("  @walk %%{\n    stringify: %s,\n    direct: [%s],\n    result_contract: %s,\n    result_keys: [%s]\n  }\n\n"
            "  def candidate_refresh_rows(artifact),\n    do: CandidateRefreshWalk.rows(artifact, @walk, &%s/2)\n\n") % (
            "true" if spec["stringify"] else "false", d, con, k, spec["row_fn"])

def main(apply):
    for f in sorted(glob.glob(D + "/*.ex")):
        src = open(f).read()
        if "def candidate_refresh_rows" not in src: continue
        spec, why = extract(src)
        if spec is None:
            print("skip", os.path.basename(f), why); continue
        print("ok  ", os.path.basename(f), spec["row_fn"], len(spec["direct"]), len(spec["keys"]))
        if not apply: continue
        cr, rr, lst, con, mp, fb = spec["spans"]
        out = src
        for m in (rr, lst, con, mp, fb):
            if m: out = out.replace(m.group(0), "", 1)
        out = out.replace(cr.group(0), render(spec), 1)
        out = out.replace("  @moduledoc false\n\n", "  @moduledoc false\n\n  alias OrbitalDynamics.OperatorReview.CandidateRefreshWalk\n", 1)
        open(f, "w").write(out)
main("--apply" in sys.argv)
