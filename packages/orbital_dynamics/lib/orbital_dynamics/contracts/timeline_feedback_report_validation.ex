defmodule OrbitalDynamics.Contracts.TimelineFeedbackReportValidation do
  @moduledoc false

  # Campaign half of the timeline artifact validators: `timeline_feedback_report.v1` embeds an
  # operator review package, which is campaign-owned. The timeline artifacts that planning
  # produces are validated by `TimelineArtifactValidation`, which does not reach this module.

  import Orbital.Artifact.PrimitiveValidation, only: [error: 2, require_fields: 4]

  alias OrbitalDynamics.Contracts.{
    OperatorReviewValidation,
    TimelineCapabilityContext,
    TimelineFeedbackReportContracts,
    TimelineFeedbackStateRegistryContracts
  }

  @contract "timeline_feedback_report.v1"

  def validate_optional(issues, _path, nil), do: issues

  def validate_optional(issues, path, %{} = report), do: validate(issues, path, report)

  def validate_optional(issues, path, _report),
    do: [error(path, "must be an object") | issues]

  def validate(issues, path, artifact) do
    issues
    |> require_fields(path, artifact, required_fields())
    |> TimelineFeedbackReportContracts.validate(
      path,
      artifact,
      TimelineCapabilityContext.timeline_feedback_report_model_limits(),
      fn acc, package ->
        OperatorReviewValidation.validate_optional_package_at(
          acc,
          path <> ".operator_review_package",
          package
        )
      end
    )
  end

  defp required_fields do
    TimelineFeedbackStateRegistryContracts.contracts()
    |> Orbital.Artifact.ContractRegistry.fetch!(@contract)
    |> Map.fetch!("required_fields")
  end
end
