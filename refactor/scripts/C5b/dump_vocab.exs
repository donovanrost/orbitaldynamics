strs = fn v -> if is_list(v) and v != [] and Enum.all?(v, &(is_binary(&1) or (is_atom(&1) and not is_nil(&1) and not is_boolean(&1)))), do: Enum.map(v, &to_string/1) end
out =
  for mod <- [OrbitalDynamics.Timeline, OrbitalDynamics.Policy, OrbitalDynamics.ManeuverReview, OrbitalDynamics.Activity, OrbitalDynamics.AuthorityContext, OrbitalDynamics.ActivityTemplateCatalog],
      Code.ensure_loaded?(mod) and function_exported?(mod, :capabilities, 0),
      {k, v} <- mod.capabilities(),
      s = strs.(v), s != nil do
    %{"src" => [inspect(mod), "capabilities", [], to_string(k)], "values" => s}
  end
limits =
  for {m, f} <- [{OrbitalDynamics.Contracts.TimelineCapabilityContext, :timeline_report_model_limits}, {OrbitalDynamics.Contracts.TimelineCapabilityContext, :timeline_feedback_report_model_limits}, {OrbitalDynamics.Contracts.PolicyCapabilityContext, :policy_model_limits}, {OrbitalDynamics.Contracts.ManeuverReviewCapabilityContext, :maneuver_recommendation_model_limits}, {OrbitalDynamics.Contracts.ManeuverReviewCapabilityContext, :maneuver_review_report_model_limits}] do
    %{"src" => [inspect(m), to_string(f), []], "values" => apply(m, f, [])}
  end
File.write!("/private/tmp/claude-501/vocab.json", JSON.encode!(%{"vocab" => out, "limits" => limits}))
IO.puts("#{length(out)} vocab, #{length(limits)} limits")
