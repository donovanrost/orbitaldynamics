"""D2f: translate the Cadence import manifest row modules into Rows specs (families/<family>/handoff_rows.ex).

Usage: gen_handoff.py [--report]   (without --report writes the modules)"""
import re, sys, glob, os
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from elixir_map import find_matching, entries, split_top

ROOT = os.path.abspath(os.path.join(os.path.dirname(__file__), "../../.."))
CI = ROOT + "/packages/orbital_dynamics/lib/orbital_dynamics/cadence_import/"
FAM = ROOT + "/packages/orbital_dynamics/lib/orbital_dynamics/campaign_evidence/families/"
CALLS = ("provider_result_artifact_value", "normalize_provider_result_artifact_fields",
         "generic_review_activity_context", "adapter_import_status")

def lit(s):
    return s.startswith('"') and s.endswith('"') and '#{' not in s and s.count('"') == 2

def tr(e, ctx):
    e = e.strip()
    if e in ctx.get("vars", {}):
        return ctx["vars"][e]
    m = re.fullmatch(r'row\["([^"#]+)"\]', e)
    if m: return '"%s"' % m.group(1)
    m = re.fullmatch(r'(\w+)\["([^"]+)"\]', e)
    if m and m.group(1) in BOUND: return '{:from, :%s, "%s"}' % (m.group(1), m.group(2))
    m = re.fullmatch(r"non_empty_map\(callbacks, (\w+)\)", e)
    if m and m.group(1) in BOUND: return "{:non_empty, {:bound, :%s}}" % m.group(1)
    if lit(e): return "{:const, %s}" % e
    if e in ("true", "false", "nil"): return "{:const, %s}" % e
    if re.fullmatch(r"-?\d+(\.\d+)?", e): return "{:const, %s}" % e
    m = re.fullmatch(r'Map\.get\(row, "([^"]+)", (.+)\)', e)
    if m:
        d = m.group(2)
        if lit(d) or d in ("true", "false", "nil", "[]", "%{}") or re.fullmatch(r"-?\d+", d):
            return '{:default, "%s", %s}' % (m.group(1), d)
    parts = split_or(e)
    if len(parts) > 1:
        t = [tr(p, ctx) for p in parts]
        if all(t): return "{:first, [%s]}" % ", ".join(t)
        return None
    m = re.fullmatch(r"(\w+)\(\s*callbacks,\s*(.*?)\s*\)", e, re.S)
    if m and m.group(1) in CALLS:
        args = [tr(a, ctx) if a.strip() != "row" else ":row" for a in split_top(m.group(2))]
        if all(args): return "{:call, :%s, [%s]}" % (m.group(1), ", ".join(args))
    m = re.fullmatch(r'"([^"#]*)#\{row\["id"\] \|\| rank\}"', e)
    if m: return None
    if e == "row": return ":row"
    return None

def split_or(e):
    out, depth, cur, i = [], 0, "", 0
    while i < len(e):
        c = e[i]
        if c == '"':
            j = i + 1
            while e[j] != '"':
                if e[j] == "\\": j += 1
                elif e[j] == "#" and e[j+1] == "{": j = find_matching(e, j + 1)
                j += 1
            cur += e[i:j+1]; i = j + 1; continue
        if c in "([{": depth += 1
        if c in ")]}": depth -= 1
        if e[i:i+4] == " || " and depth == 0:
            out.append(cur); cur = ""; i += 4; continue
        cur += c; i += 1
    out.append(cur)
    return [p.strip() for p in out]

def analyse(path):
    src = open(path).read()
    m = re.search(r"\n    %\{\n", src)
    s = m.start() + 6
    e = find_matching(src, s)
    ents = entries(src[s + 1:e])
    pre = src[src.index("def build"):m.start()]
    return src, ents, pre

STD = {
    "rank": "rank", "import_side": '"source"',
    "source_review_row_id": 'row["id"]', "source_review_type": 'row["review_type"]',
    "source_review_action": "source_review_action(callbacks, row)", "source_review_row": "row",
    "approval_status": "approval_status",
}

def build(path, report=False):
    src, ents, pre = analyse(path)
    name = os.path.basename(path)[: -len("_manifest_row.ex")]
    status_m = re.search(r'import_status = Map.get\(row, "cadence_import_status", "(\w+)"\)', pre) or \
        re.search(r'cadence_import_status = Map.get\(row, "cadence_import_status", "(\w+)"\)', pre)
    default_status = status_m.group(1) if status_m else None
    ctx = {"vars": {"approval_status": APPR}}
    if default_status:
        dflt = '{:default, "cadence_import_status", "%s"}' % default_status
        ctx["vars"]["import_status"] = dflt
        ctx["vars"]["cadence_import_status"] = dflt
        if re.search(r"has_cadence_import = cadence_import_present\?\(callbacks, row, \w+\)", pre):
            ctx["vars"]["has_cadence_import"] = "{:call, :cadence_import_present, [:row, %s]}" % dflt
    header, computed, passthrough, unknown = {}, [], [], []
    for k, v in ents:
        if k is None: unknown.append((k, v)); continue
        if v == 'row["%s"]' % k:
            passthrough.append(k); continue
        if k in STD and v == STD[k]:
            header.setdefault("have", set()).add(k); continue
        mid = re.fullmatch(r'"cadence_import:(\w+):#\{row\["id"\] \|\| rank\}"', v)
        if k == "id" and mid: header["id_type"] = mid.group(1); continue
        if k == "import_action" and lit(v): header["action"] = v; continue
        if k == "import_status":
            if v == "adapter_import_status(callbacks, import_status, approval_status)": continue
            m2 = re.fullmatch(r'adapter_import_status\(callbacks, ("\w+"), approval_status\)', v)
            if m2: computed.append((k, "{:call, :adapter_import_status, [{:const, %s}, %s]}" % (m2.group(1), APPR))); continue
        if k == "cadence_import_status" and v == "import_status": continue
        if k == "has_cadence_import" and v == "false": header["has_import"] = False; continue
        t = tr(v, ctx)
        if t: computed.append((k, t))
        else: unknown.append((k, v))
    return name, header, default_status, computed, passthrough, unknown, pre

BOUND = {"requirement", "rule_match", "policy_decision", "policy_escalation", "source_requirement", "source_rule_match"}
APPR = '{:default, "approval_status", "operator_review_required"}'


FAMILY = {"risk": "risk_explanation", "generic_review": "generic_review", "timeline_diff": "timeline_diff"}
MODNAME = lambda fam: "".join(p.capitalize() for p in fam.split("_"))

MANUAL = {
    ("freshness", "freshness_reason_count"): '{:fun, fn row -> length(List.wrap(row["stale_reasons"])) + length(List.wrap(row["unknown_reasons"])) end}',
    ("freshness", "stale_reasons"): '{:fun, &List.wrap(&1["stale_reasons"])}',
    ("freshness", "unknown_reasons"): '{:fun, &List.wrap(&1["unknown_reasons"])}',
    ("refresh_budget", "refresh_gate_status"): "{:fun, &gate_status/1}",
    ("refresh_budget", "refresh_budget_overflow_count"): '{:fun, fn row -> row["dropped_candidate_count"] || length(List.wrap(row["dropped_candidate_ids"])) end}',
    ("schema_validation", "schema_validation_issue_count"): '{:fun, fn row -> (row["error_count"] || 0) + (row["warning_count"] || 0) end}',
    ("contact_contention", "import_action"): "{:fun, &import_action/1}",
    ("operational_readiness", "import_action"): '{:call, :generic_review_import_action, [{:const, "operational_readiness_review"}]}',
}
EXTRA = {
    "refresh_budget": """
  defp gate_status(%{"invalid_candidate_limit_policy" => true}), do: "invalid_candidate_limit_policy"
  defp gate_status(_row), do: "candidate_budget_exceeded"
""",
    "contact_contention": """
  defp import_action(%{"review_type" => "contact_contention_recommendation"}), do: "review_contact_contention_resolution"
  defp import_action(_row), do: "review_contact_contention"
""",
}
MERGE = {
    "contact_contention": ["{:merge_env_fun, fn row, _env -> Map.take(row, StationCalendarContextFields.all()) end}"],
    "operational_readiness": ["{:merge_call, :operational_readiness_resource_context, [:row]}", "{:merge_call, :operational_readiness_adapter_boundary_context, [:row]}", "{:merge_call, :operational_readiness_operator_training_context, [:row]}", "{:merge_call, :operational_readiness_cadence_import_context, [:row]}"],
    "quality_gate": ["{:merge_call, :operational_readiness_cadence_import_context, [:row]}", "{:merge_call, :operational_readiness_resource_context, [:row]}"],
}
ADD = {}
BIND = {}
NOID = set()
SKIP = {"generic_review", "strategy", "proposed_contact"}

CDF = '''
  defp candidate_diff_fields(%{"candidate_diff" => %{} = diff}) do
    changed_fields = CandidateDiffFields.derive(diff)

    %{
      "invalidated_candidate_id" => diff["invalidated_candidate_id"],
      "invalidated_candidate_ids" => diff["invalidated_candidate_ids"],
      "replacement_candidate_id" => diff["replacement_candidate_id"],
      "invalidated_reason" => diff["invalidated_reason"],
      "semantic_change_reasons" => semantic_change_reasons(diff),
      "semantic_change_details" => diff["semantic_change_details"],
      "changed_fields" => changed_fields,
      "candidate_diff_changed_fields" => changed_fields,
      "candidate_diff_changed_field_count" => CandidateDiffFields.count(changed_fields),
      "candidate_diff_match_status" => diff["candidate_diff_match_status"],
      "candidate_diff_match_count" => diff["candidate_diff_match_count"],
      "semantic_match_status" => diff["semantic_match_status"],
      "semantic_match_candidate_count" => diff["semantic_match_candidate_count"],
      "semantic_match_candidate_ids" => diff["semantic_match_candidate_ids"],
      "candidate_budget_match_status" => diff["candidate_budget_match_status"],
      "candidate_budget_match_count" => diff["candidate_budget_match_count"],
      "budget_dropped_candidate_ids" => diff["budget_dropped_candidate_ids"]
    }
  end

  defp candidate_diff_fields(_row), do: %{}

  defp semantic_change_reasons(candidate_diff) do
    detail_reasons =
      candidate_diff
      |> Map.get("semantic_change_details")
      |> List.wrap()
      |> Enum.filter(&is_map/1)
      |> Enum.map(&Map.get(&1, "reason"))
      |> Enum.filter(&is_binary/1)

    case detail_reasons do
      [] ->
        candidate_diff
        |> Map.get("semantic_change_reasons")
        |> List.wrap()
        |> Enum.filter(&is_binary/1)
        |> Enum.uniq()

      reasons ->
        reasons
    end
  end

  defp bind(row) do
    source_requirement = JsonNormalization.stringify_keys(row["source_requirement"] || %{})
    policy_decision = JsonNormalization.stringify_keys(row["source_policy_decision"] || %{})

    %{
      source_requirement: source_requirement,
      rule_match: ApprovalContextPolicy.first_rule_match(row),
      source_rule_match: ApprovalContextPolicy.first_rule_match(source_requirement),
      policy_decision: policy_decision,
      policy_escalation:
        policy_decision["escalations"]
        |> ApprovalContextPolicy.preferred_escalation(row, source_requirement)
        |> JsonNormalization.stringify_keys()
    }
  end
'''

CD = '''
  defp bind(row) do
    %{reasons: semantic_change_reasons(row), changed_fields: CandidateDiffFields.derive(row)}
  end

  defp gate_status(row) do
    row["candidate_diff_match_status"] ||
      row["semantic_match_status"] ||
      row["candidate_budget_match_status"] ||
      row["invalidated_reason"] ||
      get_in(row, ["candidate_diff", "diff_reason"]) ||
      "candidate_invalidated"
  end

  defp semantic_change_reasons(row) do
    detail_reasons = semantic_change_detail_reasons(row["semantic_change_details"])

    case detail_reasons do
      [] ->
        row
        |> Map.get("semantic_change_reasons")
        |> List.wrap()
        |> Enum.filter(&is_binary/1)
        |> Enum.uniq()

      reasons ->
        reasons
    end
  end

  defp semantic_change_detail_reasons(details) do
    details
    |> List.wrap()
    |> Enum.map(&Map.get(&1, "reason"))
    |> Enum.filter(&is_binary/1)
  end
'''

PD = '''
  defp bind(row) do
    side = import_side(row)

    %{
      import_side: side,
      import_status: Map.get(row, "#{side}_cadence_import_status", "not_applicable")
    }
  end

  defp import_side(%{"replacement_activity_id" => replacement_id} = row)
       when is_binary(replacement_id) and replacement_id != "" do
    if Map.has_key?(row, "replacement_cadence_import_status"), do: "replacement", else: "source"
  end

  defp import_side(_row), do: "source"

  defp import_action(%{"repair_action" => action}) when action in ["moved", "replaced"],
    do: "import_replacement_activity"

  defp import_action(%{"repair_action" => "canceled"}), do: "cancel_source_activity"
  defp import_action(%{"repair_action" => "suppressed"}), do: "suppress_source_activity"

  defp import_action(%{"repair_action" => "preserved_executed"}),
    do: "record_preserved_executed_activity"

  defp import_action(%{"repair_action" => "preserved"}), do: "record_preserved_activity"
  defp import_action(_row), do: "review_plan_delta"

  defp sided(row, env, suffix), do: row["#{env.bound.import_side}_#{suffix}"]
'''

RF = '''
  defp approval_status(row), do: Map.get(row, "approval_status", "operator_review_required")

  defp import_action(row) do
    case approval_status(row) do
      "not_required" -> "record_realized_feedback"
      _approval_status -> "review_realized_feedback"
    end
  end

  defp import_status(row, env) do
    case env.bound.cadence_import_status do
      "invalid" -> "review_required_before_import"
      "missing" -> "blocked_missing_cadence_import"
      _status -> env.functions.adapter_import_status.("present", approval_status(row))
    end
  end

  defp has_cadence_import(%{"has_cadence_import" => value}, _env) when is_boolean(value), do: value
  defp has_cadence_import(_row, %{bound: %{cadence_import_status: "present"}}), do: true
  defp has_cadence_import(_row, _env), do: false
'''

MANUAL.update({
    ("candidate_diff", "refresh_gate_status"): "{:fun, &gate_status/1}",
    ("candidate_diff", "candidate_diff_reason_count"): "{:map, &length/1, {:bound, :reasons}}",
    ("candidate_diff", "semantic_change_reasons"): "{:bound, :reasons}",
    ("candidate_diff", "changed_fields"): "{:bound, :changed_fields}",
    ("candidate_diff", "candidate_diff_changed_fields"): "{:bound, :changed_fields}",
    ("candidate_diff", "candidate_diff_changed_field_count"): "{:map, &CandidateDiffFields.count/1, {:bound, :changed_fields}}",
    ("plan_delta", "id"): '{:text, ["cadence_import:", {:first, ["id", {:env, :rank}]}]}',
    ("plan_delta", "import_action"): "{:fun, &import_action/1}",
    ("plan_delta", "import_side"): "{:bound, :import_side}",
    ("plan_delta", "import_activity_context"): '{:map, &ProviderResultNormalization.normalize_artifact_fields/1, {:env_fun, &sided(&1, &2, "activity_context")}}',
    ("plan_delta", "cadence_import_type"): '{:env_fun, &sided(&1, &2, "cadence_import_type")}',
    ("plan_delta", "cadence_import_id"): '{:env_fun, &sided(&1, &2, "cadence_import_id")}',
    ("plan_delta", "cadence_import_contract"): '{:env_fun, &sided(&1, &2, "cadence_import_contract")}',
    ("plan_delta", "has_cadence_import"): '{:env_fun, &sided(&1, &2, "has_cadence_import")}',
    ("realized_feedback", "import_action"): "{:fun, &import_action/1}",
    ("realized_feedback", "import_status"): "{:env_fun, &import_status/2}",
    ("realized_feedback", "cadence_import_status"): "{:bound, :cadence_import_status}",
    ("realized_feedback", "has_cadence_import"): "{:env_fun, &has_cadence_import/2}",
})
EXTRA.update({"approval_requirement": CDF, "candidate_diff": CD, "plan_delta": PD, "realized_feedback": RF})
ADD.update({"plan_delta": [("import_status", '{:call, :adapter_import_status, [{:bound, :import_status}, {:default, "approval_status", "operator_review_required"}]}'),
                           ("cadence_import_status", "{:bound, :import_status}")]})
NOID.update({"plan_delta"})
BIND.update({"approval_requirement": "&bind/1", "candidate_diff": "&bind/1", "contact_intent": "&PolicyFields.handoff_bound/1", "suppression": "&PolicyFields.handoff_bound/1",
             "plan_delta": "&bind/1",
             "realized_feedback": '&bind/1'})
EXTRA["realized_feedback"] += """
  defp bind(row), do: %{cadence_import_status: row["cadence_import_status"] || "not_applicable"}
"""
MERGE["approval_requirement"] = ["{:merge_fun, &candidate_diff_fields/1}"]
ALIAS = {
    "approval_requirement": ["CadenceImport.{ApprovalContextPolicy, CandidateDiffFields, JsonNormalization}"],
    "candidate_diff": ["CadenceImport.CandidateDiffFields"],
    "contact_intent": ["CampaignEvidence.Families.PolicyFields"],
    "plan_delta": ["CadenceImport.ProviderResultNormalization"],
    "suppression": ["CampaignEvidence.Families.PolicyFields"],
}

MANUAL.update({
    ("strategy_tradeoff", "import_action"): '{:const, "review_strategy_tradeoff"}',
    ("strategy_tradeoff", "import_status"): "{:bound, :import_status}",
    ("strategy_tradeoff", "cadence_import_status"): "{:bound, :cadence_import_status}",
    ("strategy_tradeoff", "review_only"): '{:fun, fn row -> if row["recommendation_counterfactual"] == true, do: true end}',
    ("strategy_tradeoff", "importable"): '{:fun, fn row -> if row["recommendation_counterfactual"] == true, do: false end}',
})
BIND["strategy_tradeoff"] = "&bind/1"
EXTRA["strategy_tradeoff"] = """
  defp bind(row) do
    if row["recommendation_counterfactual"] == true do
      %{cadence_import_status: "not_applicable", import_status: "not_applicable"}
    else
      status = Map.get(row, "cadence_import_status", "present")
      approval = Map.get(row, "approval_status", "operator_review_required")

      %{
        cadence_import_status: status,
        import_status: ImportReadinessPolicy.adapter_import_status(status, approval)
      }
    end
  end
"""
ALIAS["strategy_tradeoff"] = ["CadenceImport.{BranchEvidenceFields, ImportReadinessPolicy}"]
MERGE["strategy_tradeoff"] = ["{:take, BranchEvidenceFields.timeline()}", "{:take, BranchEvidenceFields.readiness_quality_gate()}", "{:take, BranchEvidenceFields.contact_allocation()}"]
MERGE["strategy_recommendation"] = ["{:take, RiskContext.all_context_keys()}"] + MERGE["strategy_tradeoff"]
ALIAS["strategy_recommendation"] = ["CadenceImport.BranchEvidenceFields", "CampaignEvidence.Families.RiskContext"]

def emit(name):
    p = CI + name + "_manifest_row.ex"
    name, header, ds, computed, pt, unknown, pre = build(p)
    fam = FAMILY.get(name, name)
    if name == "suppression":
        unknown = [(k, v) for k, v in unknown if k not in ("id", "import_action")]
    todo = [(k, v) for k, v in unknown if (name, k) not in MANUAL]
    if todo:
        raise SystemExit("unhandled %s: %s" % (name, todo))
    for k, v in unknown:
        computed.append((k, MANUAL[(name, k)]))
    computed += ADD.get(name, [])
    if name == "candidate_diff":
        src = open(p_).read() if False else open(CI + "candidate_diff_manifest_row.ex").read()
        fields = re.search(r"~w\((.*?)\)", src, re.S).group(1).split()
        pt += [f for f in fields if f not in pt]
    if name == "suppression":
        args = ['"#{type}_suppression"', '"review_#{type}_suppression"']
    else:
        args = ['"%s"' % header["id_type"] if name not in NOID else "nil", header.get("action", "nil")]
    args.append('"%s"' % ds if ds else "nil")
    have = header.get("have", set())
    missing = [k for k in ("rank", "import_side", "source_review_row_id", "source_review_type", "source_review_action", "source_review_row", "approval_status") if k not in have]
    # entries the spec supplies itself (import_side etc.) are fine: they override the header
    missing = [k for k in missing if k not in {c[0] for c in computed}]
    opts = ", has_import: false" if header.get("has_import") is False else ""
    if missing:
        opts += ", except: [%s]" % ", ".join('"%s"' % k for k in missing)
    hdr = "HandoffRows.header(%s%s)" % (", ".join(args), opts)
    body = "      computed:\n        %s" % hdr
    if computed:
        body += " ++\n          [\n" + ",\n".join("            {\"%s\", %s}" % c for c in computed) + "\n          ]"
    body += ",\n      passthrough: [\n" + ",\n".join('        "%s"' % k for k in pt) + "\n      ]"
    if name in MERGE:
        body += ",\n      merge: [%s]" % ", ".join(MERGE[name])
    if name in BIND:
        body += ",\n      bind: %s" % BIND[name]
    alias = "  alias OrbitalDynamics.CampaignEvidence.Families.HandoffRows\n"
    if name == "contact_contention":
        alias += "  alias OrbitalDynamics.CadenceImport.StationCalendarContextFields\n"
    for a in ALIAS.get(name, []):
        alias += "  alias OrbitalDynamics.%s\n" % a
    sig = "spec(type)" if name == "suppression" else "spec"
    text = ("defmodule OrbitalDynamics.CampaignEvidence.Families.%s.HandoffRows do\n"
            "  @moduledoc \"The Cadence import manifest row of a %s review row.\"\n\n%s\n"
            "  @doc \"The row spec (see `Orbital.Lineage.Rows`).\"\n  def %s do\n    %%{\n%s\n    }\n  end\n%s"
            "end\n") % (MODNAME(fam), fam.replace("_", " "), alias, sig, body, EXTRA.get(name, ""))
    d = FAM + fam
    os.makedirs(d, exist_ok=True)
    open(d + "/handoff_rows.ex", "w").write(text)
    return fam

if __name__ == "__main__":
    fams = []
    for p in sorted(glob.glob(CI + "*_manifest_row.ex")):
        n = os.path.basename(p)[: -len("_manifest_row.ex")]
        if n in SKIP: continue
        fams.append(emit(n))
    print(fams)
