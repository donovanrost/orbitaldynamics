"""A2: replace the remaining private SHA-256 / canonical-JSON helpers in orbital_planning
with Artifact.Encoding calls.  Usage: python3 -I inline_digests.py <repo-root>"""
import re, sys
root = sys.argv[1] + "/packages/orbital_planning/lib/orbital_dynamics/"
ALIAS = "  alias OrbitalDynamics.Artifact.Encoding\n"

def edit(rel, subs, regex=()):
    p = root + rel
    s = open(p).read()
    for old, new in subs:
        assert old in s, (rel, old)
        s = s.replace(old, new)
    for pat, new in regex:
        s, n = re.subn(pat, new, s, flags=re.S)
        assert n, (rel, pat)
    if ALIAS not in s:
        m = re.search(r"^  alias ", s, re.M)
        if m:
            s = s[:m.start()] + ALIAS + s[m.start():]
        else:
            m = re.search(r'^  @moduledoc (?:false|""".*?""")\n', s, re.M | re.S)
            s = s[:m.end()] + "\n" + ALIAS + s[m.end():]
    open(p, "w").write(s)

edit("study_runner.ex", [("""        :crypto.hash(:sha256, object_code)
        |> Base.encode16(case: :lower)""", "        Encoding.sha256_hex(object_code)")])
edit("study_checkpoint.ex", [("term_sha256(", "Encoding.term_digest("), ("sha256(payload)", "Encoding.sha256_hex(payload)"),
                             ("{:ok, sha256(contents)}", "{:ok, Encoding.sha256_hex(contents)}")],
     [(r"  defp Encoding\.term_digest\(term\) do.*?\n  end\n\n  defp sha256\(content\) do.*?\n  end\n\n", "")])
edit("authority_context.ex", [("""      :crypto.hash(:sha256, :erlang.term_to_binary(stable_input, [:deterministic]))
      |> Base.encode16(case: :lower)""", "      Encoding.term_digest(stable_input)")])
edit("study/manifest.ex", [("sha256: sha256(content)", "sha256: Encoding.sha256_hex(content)")],
     [(r"  defp sha256\(content\) do.*?\n  end\n\n", "")])
for rel in ("resource_state_trace.ex", "communications/downlink_link_budget.ex"):
    edit(rel, [], [(r"  defp digest\(value\) do.*?\n  end\n\n", "")])
edit("resource_state_trace.ex", [("<> digest(core)", "<> Encoding.term_digest(core)"),
                                 ("digest = digest({source_activity, Enum.sort(reason_codes)})",
                                  "digest = Encoding.term_digest({source_activity, Enum.sort(reason_codes)})")])
edit("communications/downlink_link_budget.ex", [("<> digest(stringify_keys(core))", "<> Encoding.term_digest(stringify_keys(core))")])
edit("communications/link_capacity/relay_data_path.ex", [("""          |> :erlang.term_to_binary()
          |> then(&:crypto.hash(:sha256, &1))
          |> Base.encode16(case: :lower)
""", """          |> :erlang.term_to_binary()
          |> Encoding.sha256_hex()
""")])
edit("timeline/revision_replay.ex", [("IO.iodata_to_binary(canonical_json(row))", "IO.iodata_to_binary(Encoding.canonical_json(row))")],
     [(r"  defp content_id\(prefix, value\) do.*?\n  end\n\n  defp canonical_json\(%\{\}.*?  defp canonical_json\(value\), do: :json.encode\(value\)\n\n",
       "  defp content_id(prefix, value), do: prefix <> Encoding.content_digest(value)\n\n")])

# the Timeline-private copy of the scalar encoder is gone; callers use Encoding.encode_scalar/1
import os
for rel in ("timeline/candidate_rejection_condition_policy.ex", "timeline/activity_lifecycle_context.ex"):
    p = root + rel
    s = open(p).read()
    open(p, "w").write(s.replace("OrbitalDynamics.Timeline.ArtifactValueEncodingPolicy.encode/1",
                                 "OrbitalDynamics.Artifact.Encoding.encode_scalar/1"))
if os.path.exists(root + "timeline/artifact_value_encoding_policy.ex"):
    os.remove(root + "timeline/artifact_value_encoding_policy.ex")
