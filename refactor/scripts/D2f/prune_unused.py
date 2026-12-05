"""D2f: drop aliases and module attributes the dedupe left unused (OperatorReview modules)."""
import glob, re
def refs(body, name):
    return len(re.findall(r"(?<![\w.])%s\b" % re.escape(name), body))
for f in glob.glob("packages/orbital_dynamics/lib/orbital_dynamics/operator_review/*.ex"):
    s = open(f).read(); o = s
    for attr in ("schema_contract", "provider_result_map_value_keys", "cadence_import_statuses"):
        if re.search(r"^  @%s\b" % attr, s, re.M) and len(re.findall(r"@%s\b" % attr, s)) == 1 and not f.endswith(("capabilities.ex", "package_builder.ex")):
            s = re.sub(r"^  @%s\b.*\n" % attr, "", s, flags=re.M)
    for mod in ("Capabilities", "PackageBuilder"):
        if f.endswith(("capabilities.ex", "package_builder.ex")): continue
        uses = len(re.findall(r"(?<![\w.])%s\." % mod, s))
        if uses == 0:
            s = re.sub(r"^  alias OrbitalDynamics\.OperatorReview\.%s\n" % mod, "", s, flags=re.M)
            s = re.sub(r"\{%s, " % mod, "{", s)
            s = re.sub(r", %s\}" % mod, "}", s)
            s = re.sub(r"^  alias OrbitalDynamics\.OperatorReview\.\{%s\}\n" % mod, "", s, flags=re.M)
            s = re.sub(r"^    %s,?\n" % mod, "", s, flags=re.M)
    if s != o:
        s = re.sub(r"\n\n\n+", "\n\n", s)
        open(f, "w").write(s)
