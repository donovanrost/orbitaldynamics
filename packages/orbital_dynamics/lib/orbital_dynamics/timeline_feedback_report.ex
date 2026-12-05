defmodule OrbitalDynamics.TimelineFeedbackReport do
  @moduledoc """
  Builds the complete `timeline_feedback_report.v1` artifact.

  `OrbitalDynamics.TimelineFeedback.reconciliation/3` matches planned and
  realized activities. The report hands its rows on to operator review and
  Cadence import, so it also carries the operator review package built from it
  and the Cadence import manifest built from that package.
  """

  alias OrbitalDynamics.{CadenceImport, OperatorReview, TimelineFeedback}

  @doc "Reconciles planned with realized activities and adds the review and import handoffs."
  def reconcile(planned_activities, realized_activities, opts \\ []) do
    report = TimelineFeedback.reconciliation(planned_activities, realized_activities, opts)
    operator_review_package = OperatorReview.from_timeline_feedback_report(report)

    report
    |> Map.put("operator_review_package", operator_review_package)
    |> Map.put(
      "cadence_import_manifest",
      CadenceImport.from_operator_review_package(operator_review_package)
    )
  end
end
