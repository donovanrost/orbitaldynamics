defmodule Orbital.ReplanningEvidence.ReviewFeedbackEvents do
  @moduledoc """
  The success-feedback events of an operator-review row that the realized-feedback and the
  operational-timeline pressure builders share: contact success, station throughput, observation
  success and maneuver execution uncertainty.

  The two builders emit the same event fields and differ only in the event context `ctx`, a map
  with `:scope` (the `"feedback_scope"`), `:reasons` (the derivation reasons) and, for the success
  events, `:quality` (whether the image-quality fields of the row are copied too). Each kind
  declares its type, subject field and outcome fields below; the row fields, feedback weights,
  trust boundary and the empty-value rule are common.
  """

  import Orbital.ReplanningEvidence.PressureSupport,
    only: [put_feedback_weight_fields: 2, put_observation_quality_feedback_fields: 2]

  alias Orbital.Artifact.Encoding
  alias Orbital.CampaignEvidence.ActivityTiming
  alias Orbital.CampaignEvidence.ProviderResultValues
  alias Orbital.CampaignEvidence.RealizedFeedbackContext
  alias Orbital.ReplanningEvidence.FeedbackNumericValues
  alias Orbital.ReplanningEvidence.ManeuverReviewExecutionUncertainty
  alias Orbital.ReplanningEvidence.PressureSupport

  @type ctx :: %{
          required(:scope) => String.t(),
          required(:reasons) => [String.t()],
          optional(:quality) => boolean()
        }

  # kind => event type, the subject field and the value it (and the feedback key) is read from,
  # the outcome factor field, and the row fields copied beside it (`{field, :result}` is a
  # provider result value).
  @kinds %{
    contact: %{
      type: "contact_success_feedback",
      subject: {"ground_station_id", :station},
      factor: "contact_success_factor",
      copy: [{"contact_result", :result}]
    },
    station_throughput: %{
      type: "station_throughput_feedback",
      subject: {"ground_station_id", :station},
      factor: "station_throughput_factor",
      copy: ["actual_throughput_mb", "estimated_throughput_mb"]
    },
    observation: %{
      type: "observation_success_feedback",
      subject: {"target_id", :target},
      factor: "observation_success_factor",
      copy: [{"observation_result", :result}]
    }
  }

  @doc "The success event of `kind` (`:contact`, `:station_throughput`, `:observation`) for `row`."
  @spec success_event(atom(), map(), String.t() | nil, number(), ctx()) :: map()
  def success_event(kind, row, source_path, value, ctx) do
    spec = Map.fetch!(@kinds, kind)
    {subject_field, subject_kind} = spec.subject
    subject = subject(subject_kind, row)

    %{
      "type" => spec.type,
      subject_field => subject,
      spec.factor => FeedbackNumericValues.clamp_unit_interval(value)
    }
    |> Map.merge(Map.new(spec.copy, &copied(&1, row)))
    |> Map.merge(row_fields(row))
    |> Map.merge(
      PressureSupport.review_feedback_tail(row, source_path, ctx.scope,
        reasons: ctx.reasons,
        key: subject
      )
    )
    |> put_feedback_weight_fields(row)
    |> put_quality(row, Map.get(ctx, :quality, false))
    |> Encoding.compact_map()
  end

  @doc """
  The maneuver execution uncertainty event of `row`, or `nil` when the row has no uncertainty
  entry or no activity.
  """
  @spec maneuver_uncertainty_event(map(), String.t() | nil, ctx()) :: map() | nil
  def maneuver_uncertainty_event(row, source_path, ctx) do
    entry = ManeuverReviewExecutionUncertainty.entry(row)
    activity_id = RealizedFeedbackContext.activity_id(row)

    if entry == %{} or activity_id in [nil, ""] do
      nil
    else
      Map.new(
        ~w(execution_uncertainty_status execution_uncertainty timing_3sigma_s delta_v_3sigma_km_s delta_v_3sigma_magnitude_km_s execution_uncertainty_source),
        &{&1, entry[&1]}
      )
      |> Map.merge(%{
        "type" => "maneuver_execution_uncertainty_feedback",
        "activity_id" => activity_id,
        "scenario_id" => row["scenario_id"],
        "starts_at_s" => ActivityTiming.activity_raw_start(row) || 0.0,
        "ends_at_s" => ActivityTiming.activity_raw_end(row),
        "required_operator_action" => row["required_operator_action"],
        "scheduler_handoff_status" => row["scheduler_handoff_status"],
        "timeline_id" => RealizedFeedbackContext.explicit_timeline_id(row),
        "maneuver_id" => row["maneuver_id"]
      })
      |> Map.merge(
        PressureSupport.review_feedback_tail(row, source_path, ctx.scope,
          reasons: ctx.reasons,
          key: activity_id
        )
      )
      |> Encoding.compact_map()
    end
  end

  defp row_fields(row) do
    %{
      "activity_id" => RealizedFeedbackContext.activity_id(row),
      "scenario_id" => row["scenario_id"],
      "starts_at_s" => ActivityTiming.activity_raw_start(row) || 0.0,
      "ends_at_s" => ActivityTiming.activity_raw_end(row),
      "required_operator_action" => row["required_operator_action"],
      "timeline_id" => RealizedFeedbackContext.explicit_timeline_id(row)
    }
  end

  defp subject(:station, row), do: Map.get(row, "ground_station_id") || Map.get(row, "station_id")
  defp subject(:target, row), do: Map.get(row, "target_id") || Map.get(row, "id")

  defp copied({field, :result}, row), do: {field, ProviderResultValues.artifact_value(row[field])}
  defp copied(field, row), do: {field, row[field]}

  defp put_quality(event, row, true), do: put_observation_quality_feedback_fields(event, row)
  defp put_quality(event, _row, false), do: event
end
