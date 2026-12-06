#!/usr/bin/env python3 -I
"""F8 step 1: replace the Cadence vocabulary with the scheduler-handoff vocabulary.

Rewrites file contents and file/dir names under packages/, apps/ and refactor/renames/.
Cadence adapter material (consumer conformance, `cadence_consumer_*` contracts) is
protected and moved to OrbitalDynamics.Cadence. Time-cadence words (output_cadence_s,
sample cadence, ...) are untouched because every rule is anchored on the Cadence
*import/handoff* vocabulary.
Usage: rename_vocab.py [--dry]
"""
import os, re, subprocess, sys

ROOT = subprocess.check_output(["git", "rev-parse", "--show-toplevel"], text=True).strip()
DRY = "--dry" in sys.argv
EXT = {".ex", ".exs", ".json", ".md", ".ts", ".vue", ".eex", ".heex", ".txt", ".js"}
SKIP_DIRS = {"_build", "deps", "node_modules", ".git", ".elixir_ls"}
PROTECT = ["cadence_consumer_", "CadenceConsumer"]  # adapter vocabulary stays

CODE_RULES = [
    # --- adapter (moves to OrbitalDynamics.Cadence) ---
    (r"\bOrbitalDynamics\.CadenceImport\.(Adapter|ConsumerConformance)\b", r"OrbitalDynamics.Cadence.\1"),
    (r"\bCadenceImport\.(Adapter|ConsumerConformance)\b", r"Cadence.\1"),
    (r"\bCadenceImport\.(bounded_dry_run|dry_run)\b", r"Cadence.\1"),
    (r"\bcadence_import/(adapter|consumer_conformance)", r"cadence/\1"),
    # --- modules ---
    (r"\bCadenceImportGate\b", "HandoffGate"),
    (r"\bCadenceImport\b", "HandoffManifest"),
    (r"CadenceImport(?=[A-Z])", "SchedulerHandoff"),
    (r"CadenceSourceReview", "SchedulerHandoffSourceReview"),
    (r"ActivityCadence(?=[A-Z])", "ActivitySchedulerHandoff"),
    # --- snake case ---
    (r"\bcadence_import/", "handoff_manifest/"),  # directory
    (r"\bcadence_import\.ex\b", "handoff_manifest.ex"),
    (r"cadence_import_gate", "handoff_gate"),
    (r"cadence_import", "scheduler_handoff"),
    (r"(?<![A-Za-z0-9])cadence_((?:[a-z0-9]+_)*)row\b", r"scheduler_handoff_\1row"),
    # ---- end of core rules (adapter files get only the rules above) ----
    (r"cadence_write", "scheduler_write"),
    (r"does_not_write_cadence", "does_not_write_scheduler"),
    (r"no_cadence_authorization", "no_scheduler_authorization"),
    (r"no_cadence_api", "no_scheduler_api"),
    (r"or_cadence_adapter", "or_scheduler_adapter"),
    (r"provider_or_cadence_writes", "provider_or_scheduler_writes"),
    (r"live_cadence_client", "live_scheduler_client"),
    (r"a_cadence_consumer", "a_scheduler_consumer"),
    (r"unsupported_cadence\b", "unsupported_scheduler"),
    (r"validate_cadence_handoff", "validate_scheduler_handoff_fields"),
    (r"cadence_activity_type", "handoff_activity_type"),
    (r"(?<![A-Za-z0-9])cadence_(id|status|integration|manifest|rows|type|branch_targets|authority_targets|approval_source|snapshot|strategy_sources|policy_and_repair_fields|handoff)\b", r"scheduler_handoff_\1"),
    (r"validate_cadence_", "validate_scheduler_handoff_"),
    (r"required_cadence_strategy", "required_scheduler_handoff_strategy"),
    (r"optional_cadence_repair", "optional_scheduler_handoff_repair"),
    (r"expected_cadence_manifest", "expected_scheduler_handoff_manifest"),
    # --- prose ---
    (r"Cadence import manifests?", lambda m: m.group(0).replace("Cadence import", "scheduler handoff")),
    (r"Cadence import", "scheduler handoff"),
    (r"cadence import", "scheduler handoff"),
    (r"Cadence-import", "scheduler-handoff"),
    (r"Cadence-facing", "scheduler-facing"),
    (r"Cadence-side", "scheduler-side"),
    (r"\b(write|writes|writing|import|imports|importing|to|for|and|that|so) Cadence\b(?!\.[A-Za-z_])(?! dry)", r"\1 the scheduler"),
    (r"Cadence (writes|status|and)", r"scheduler \1"),
    (r"Cadence APIs", "scheduler APIs"),
    (r"Cadence API", "scheduler API"),
    (r"Cadence state", "scheduler state"),
    (r"Cadence client", "scheduler client"),
    (r"Cadence consumer", "scheduler consumer"),
    (r"Cadence schedule", "scheduler schedule"),
]
_cut = next(i for i, (a, _) in enumerate(CODE_RULES) if a == "cadence_write")
CORE_RULES = [(re.compile(a), b) for a, b in CODE_RULES[:_cut]]
CODE_RULES = [(re.compile(a), b) for a, b in CODE_RULES]
ADAPTER_MARKERS = ("/cadence/", "cadence_consumer_conformance_test")

PATH_RULES = [
    (re.compile(r"cadence_import/(adapter|consumer_conformance)"), r"cadence/\1"),
    (re.compile(r"cadence_import_consumer_conformance"), "cadence_consumer_conformance"),
    (re.compile(r"cadence_import_gate"), "handoff_gate"),
    (re.compile(r"(?<![a-z_])cadence_import(?=[/.])"), "handoff_manifest"),
    (re.compile(r"cadence_import_test\b"), "handoff_manifest_test"),
    (re.compile(r"cadence_import"), "scheduler_handoff"),
    (re.compile(r"cadence_source_review"), "scheduler_handoff_source_review"),
    (re.compile(r"plan_activity_cadence"), "plan_activity_scheduler_handoff"),
    (re.compile(r"cadence_row"), "scheduler_handoff_row"),
]

def rewrite(text, core_only=False):
    holes = {}
    def hide(m):
        k = f"\x00{len(holes)}\x00"; holes[k] = m.group(0); return k
    for p in PROTECT:
        text = re.sub(re.escape(p) + r"[A-Za-z0-9_.]*", hide, text)
    for pat, rep in (CORE_RULES if core_only else CODE_RULES):
        text = pat.sub(rep, text)
    for k, v in holes.items():
        text = text.replace(k, v)
    return text

def rename_path(rel):
    out = rel
    for pat, rep in PATH_RULES:
        out = pat.sub(rep, out)
    return out

def walk():
    for top in ("packages", "apps", os.path.join("refactor", "renames")):
        base = os.path.join(ROOT, top)
        for d, dirs, files in os.walk(base):
            dirs[:] = [x for x in dirs if x not in SKIP_DIRS]
            for f in files:
                yield os.path.relpath(os.path.join(d, f), ROOT)

changed = moved = 0
for rel in sorted(walk()):
    if os.path.splitext(rel)[1] not in EXT:
        continue
    full = os.path.join(ROOT, rel)
    try:
        text = open(full, encoding="utf-8").read()
    except Exception:
        continue
    new = rewrite(text, core_only=any(m in rel for m in ADAPTER_MARKERS))
    if new != text:
        changed += 1
        if not DRY:
            open(full, "w", encoding="utf-8").write(new)
    if "cadence" in rel.lower() and "cadence_consumer" not in rel:
        dst = rename_path(rel)
        if dst != rel:
            moved += 1
            if DRY:
                print("mv", rel, "->", dst)
            else:
                os.makedirs(os.path.dirname(os.path.join(ROOT, dst)), exist_ok=True)
                subprocess.check_call(["git", "mv", rel, dst], cwd=ROOT)
print("content changed:", changed, "moved:", moved)
