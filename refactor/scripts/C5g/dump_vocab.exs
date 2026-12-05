# C5g: dumps producer vocabularies and model limits for vocab.py (SPEC_GUIDE step 3).
#   cd packages/orbital_dynamics && mix run ../../refactor/scripts/C5g/dump_vocab.exs
strs = fn v -> if is_list(v) and v != [] and Enum.all?(v, &(is_binary(&1) or (is_atom(&1) and not is_nil(&1) and not is_boolean(&1)))), do: Enum.map(v, &to_string/1) end
mods = [OrbitalDynamics.OperatorReview, OrbitalDynamics.OperationalReadiness, OrbitalDynamics.TimelineFeedback,
        OrbitalDynamics.CadenceImport, OrbitalDynamics.CandidateRefresh, OrbitalDynamics.Timeline, OrbitalDynamics.Policy,
        OrbitalDynamics.ManeuverReview, OrbitalDynamics.Activity]
vocab =
  for mod <- mods, Code.ensure_loaded?(mod) and function_exported?(mod, :capabilities, 0),
      {k, v} <- mod.capabilities(), s = strs.(v), s != nil do
    %{"src" => [inspect(mod), "capabilities", [], to_string(k)], "values" => s}
  end
alias OrbitalDynamics.Contracts, as: C
#OrbitalDynamics.Contracts
limits =
  for {m, f} <- [{C.CadenceImportCapabilityContext, :cadence_import_manifest_model_limits},
                 {C.OperatorReviewCapabilityContext, :operator_review_package_model_limits},
                 {C.OperationalReadinessCapabilityContext, :operational_readiness_model_limits},
                 {C.OperationalReadinessCapabilityContext, :operational_readiness_gate_summary_model_limits},
                 {C.OperationalReadinessCapabilityContext, :operational_execution_boundary_summary_model_limits},
                 {C.OperationalReadinessCapabilityContext, :operational_import_eligibility_summary_model_limits},
                 {C.OperationalReadinessCapabilityContext, :quality_gate_summary_model_limits},
                 {C.OperationalReadinessCapabilityContext, :quality_gate_unavailable_resource_summary_model_limits},
                 {C.OperationalReadinessCapabilityContext, :quality_gate_operator_training_summary_model_limits},
                 {C.OperationalReadinessCapabilityContext, :quality_gate_schema_validation_summary_model_limits},
                 {C.OperationalReadinessCapabilityContext, :quality_gate_import_readiness_summary_model_limits},
                 {C.TimelineCapabilityContext, :timeline_feedback_report_model_limits},
                 {C.TimelineCapabilityContext, :timeline_report_model_limits}] do
    %{"src" => [inspect(m), to_string(f), []], "values" => apply(m, f, [])}
  end
File.write!("/private/tmp/claude-501/c5g/vocab.json", JSON.encode!(%{"vocab" => vocab, "limits" => limits}))
IO.puts("#{length(vocab)} vocab, #{length(limits)} limits")
