"""D2f: replace the row map literal of an operator review module by a Rows spec in
families/<family>/review_rows.ex.

Usage: gen_review.py <or_file> <Family> <family_dir> <literal-index-with-most-entries> [--via fun]
The preamble statements of the literal stay at the call site; the variables they bind are passed as `bound`."""
import re, sys, os, textwrap
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from or_literals import *
import gen_handoff

def main(or_name, family_mod, family_dir, via_fun, min_entries=int(os.environ.get("MIN", "100"))):
    path = OR + or_name
    src = open(path).read()
    lit = [l for l in literals(src) if len(l["entries"]) >= min_entries][0]
    pre = src[lit["fn_at"]:lit["start"]]
    vm = re.match(r"fn \{(\w+), index\} ->", pre)
    rv = vm.group(1) if vm else "row"
    lit["rowvar"] = rv
    if rv != "row":
        lit["entries"] = [(k, re.sub(r"(?<![\w.\"])%s\b(?!\")" % rv, "row", v)) for k, v in lit["entries"]]
        pre = re.sub(r"(?<![\w.\"])%s\b(?!\")" % rv, "row", pre)
    head = re.match(r"fn \{row, index\} ->\n", pre.replace("fn {row, index} ->", "fn {row, index} ->", 1))
    pre_body = pre[head.end():] if head else ""
    # variables bound by the preamble
    names = []
    for m in re.finditer(r"^\s*(\{[^=]*\}|\w+) =(?:\s|$)", pre_body, re.M):
        for n in re.findall(r"\w+", m.group(1)):
            if n not in names: names.append(n)
    names = [n for n in names if n != "row"]
    bound_names = set(names)
    # local helper functions of the OR module that the spec calls
    local_fns = set(re.findall(r"^  defp? (\w+)", src, re.M))
    gen_handoff.BOUND = bound_names | {"requirement", "rule_match", "policy_decision", "policy_escalation"}
    ctx = {"vars": {}}
    passthrough, via, computed = [], [], []
    used_locals, used_support = set(), set()
    support = ["review_id", "non_empty_map", "provider_result_artifact_value", "stringify_keys", "first_map", "compact_map", "encode_value"]
    for k, v in lit["entries"]:
        if v == 'row["%s"]' % k:
            passthrough.append(k); continue
        if via_fun and v == '%s(row, "%s")' % (via_fun, k):
            via.append(k); continue
        if v == "source": computed.append((k, "{:env, :source}")); continue
        if v == "row": computed.append((k, ":row")); continue
        if v in bound_names: computed.append((k, "{:bound, :%s}" % v)); continue
        t = gen_handoff.tr(v, ctx)
        if t and "callbacks" not in t and "{:call" not in t:
            computed.append((k, t)); continue
        e = v
        e = re.sub(r"\bindex\b", "env.index", e)
        e = re.sub(r"(?<![\w\"])source\b(?![\w\"])", "env.source", e)
        for n in sorted(bound_names | {"requirement", "rule_match", "policy_decision", "policy_escalation"}):
            if n in ("row",): continue
            e = re.sub(r"(?<![\w.\"])%s\b(?=[\[\),\s]|$)" % n, "env.bound.%s" % n, e)
        for f in local_fns:
            if re.search(r"(?<![\w.])%s\(" % f, e):
                used_locals.add(f)
                e = re.sub(r"(?<![\w.])%s\(" % f, "%s.%s(" % (family_mod_or(or_name), f), e)
        for f in support:
            if re.search(r"(?<![\w.])%s\(" % f, e) and f not in used_locals: used_support.add(f)
        e = " ".join(e.split())
        args = "%s, %s" % ("row" if re.search(r"\brow\b", e) else "_row", "env" if "env." in e else "_env")
        computed.append((k, "{:env_fun, fn %s -> %s end}" % (args, e)))
    return src, lit, pre_body, names, passthrough, via, computed, used_locals, used_support

def family_mod_or(or_name):
    return "OrbitalDynamics.OperatorReview." + "".join(p.capitalize() for p in or_name[:-3].split("_"))

def pack(keys, indent):
    return ("\n" + " " * indent).join(textwrap.wrap(" ".join(keys), width=88 - indent))

SUFFIX = os.environ.get("SUFFIX", "")  # D3c3: several literals in one module -> <suffix>_review_rows.ex
SMOD = "".join(w.capitalize() for w in SUFFIX.split("_")) if SUFFIX else ""

def apply(or_name, family_mod, family_dir, via_fun):
    src, lit, pre_body, names, pt, via, computed, locals_, support = main(or_name, family_mod, family_dir, via_fun)
    or_mod = family_mod_or(or_name)
    imp = ""
    if support:
        imp = "  import OrbitalDynamics.OperatorReview.RowSupport, only: [%s]\n\n" % ", ".join(
            "%s: 1" % n for n in sorted(support))
    body = "      computed: [\n" + ",\n".join('        {"%s", %s}' % c for c in computed) + "\n      ]"
    if pt:
        body += ",\n      passthrough: ~w(\n        %s\n      )" % pack(pt, 8)
    if via:
        body += ",\n      via: [\n        {&%s.%s/2,\n         ~w(\n           %s\n         )}\n      ]" % (or_mod, via_fun, pack(via, 11))
    text = ("defmodule OrbitalDynamics.CampaignEvidence.Families.%s.SMODReviewRows do\n"
            "  @moduledoc \"\"\"\n  The operator review row of the %s family (see `Orbital.Lineage.Rows`). The caller binds the\n"
            "  values its preamble computed: %s.\n  \"\"\"\n\n%s  @doc \"The row spec.\"\n  def spec do\n    %%{\n%s\n    }\n  end\nend\n"
            ) % (family_mod, family_dir.replace("_", " "), ", ".join(names) or "none", imp, body)
    text = text.replace("SMODReviewRows", SMOD + "ReviewRows")
    d = gen_handoff.FAM + family_dir
    os.makedirs(d, exist_ok=True)
    open(d + "/" + (SUFFIX + "_" if SUFFIX else "") + "review_rows.ex", "w").write(text)
    # patch the OR module
    call = ("FamilyReviewRows.spec()", )
    bound = ", ".join("%s: %s" % (n, n) for n in names)
    repl = "Rows.build(Family" + SMOD + "ReviewRows.spec(), " + lit["rowvar"] + ", %%{source: source, index: index, bound: %%{%s}})" % bound
    new = src[:lit["start"]] + repl + src[lit["end"]:]
    for f in locals_:
        new = re.sub(r"^  defp %s\b" % f, "  def %s" % f, new, flags=re.M)
    alias = "  alias OrbitalDynamics.CampaignEvidence.Families.%s." % family_mod + SMOD + "ReviewRows, as: Family" + SMOD + "ReviewRows\n"
    if "alias Orbital.Lineage.Rows" not in new:
        alias = "  alias Orbital.Lineage.Rows\n" + alias
    new = new.replace("  @moduledoc false\n\n", "  @moduledoc false\n\n" + alias + "\n", 1)
    open(OR + or_name, "w").write(new)
    print("applied", or_name, len(pt), len(via), len(computed))

if __name__ == "__main__" and len(sys.argv) > 1 and sys.argv[1] == "--apply":
    or_name, family_mod, family_dir = sys.argv[2:5]
    via_fun = sys.argv[6] if len(sys.argv) > 6 and sys.argv[5] == "--via" else None
    apply(or_name, family_mod, family_dir, via_fun)
    sys.exit(0)

if __name__ == "__main__":
    or_name, family_mod, family_dir = sys.argv[1:4]
    via_fun = sys.argv[5] if len(sys.argv) > 5 and sys.argv[4] == "--via" else None
    src, lit, pre_body, names, pt, via, computed, locals_, support = main(or_name, family_mod, family_dir, via_fun)
    print(or_name, "pt", len(pt), "via", len(via), "computed", len(computed), "locals", sorted(locals_), "support", sorted(support), "bound", names)
    for k, c in computed: print("   ", k, c[:160])
