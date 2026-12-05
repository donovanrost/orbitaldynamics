"""D2f: write the passthrough key lists of the row specs as ~w sigils, several keys per line."""
import re, glob, textwrap
FAM = "packages/orbital_dynamics/lib/orbital_dynamics/campaign_evidence/families/"
PAT = re.compile(r"^( *)passthrough: \[\n((?:\s+\"[a-z0-9_]+\",?\n)+)\s+\]", re.M)
for f in glob.glob(FAM + "*/handoff_rows.ex") + glob.glob(FAM + "*/review_rows.ex"):
    s = open(f).read()
    def repl(m):
        indent = m.group(1)
        keys = re.findall(r'"([a-z0-9_]+)"', m.group(2))
        lines = textwrap.wrap(" ".join(keys), width=88 - len(indent) - 4)
        body = ("\n" + indent + "  ").join(lines)
        return "%spassthrough: ~w(\n%s  %s\n%s)" % (indent, indent, body, indent)
    n = PAT.sub(repl, s)
    if n != s:
        open(f, "w").write(n)
        print(f.split("/")[-2], s.count("\n") - n.count("\n"))
