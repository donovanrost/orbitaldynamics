defmodule Orbital.Timeline.Feedback.RealizedFeedbackValidation do
  @moduledoc false

  alias Orbital.Timeline.Feedback.{ArtifactValue, SuccessFactor}

  @fractions ~w(contact_success_factor command_success_factor observation_success_factor maneuver_success_factor completed_fraction capacity_pack_capacity_fraction image_quality_score cloud_cover_fraction blur_score)
  @checks Enum.map(
            @fractions,
            &{&1, :unit_interval_number_status, "entry_must_be_unit_interval_number"}
          ) ++
            [{"feedback_weight", :nonnegative_number_status, "entry_must_be_nonnegative_number"}]

  # Unvalidated review rows retain the raw evidence. Remove invalid weights
  # and their associated source labels before deriving normalized facts.
  def sanitize(activity) do
    {clean, issues} =
      Enum.reduce(@checks, {activity, []}, fn {field, check, reason}, {row, issues} = acc ->
        case row do
          %{^field => value} ->
            case apply(SuccessFactor, check, [value]) do
              {tag, bad} when tag in [:invalid_number, :invalid_shape] ->
                issue = %{
                  "field" => field,
                  "reason" => reason,
                  "invalid_feedback_shape" => ArtifactValue.stringify_keys(bad)
                }

                {Map.drop(row, [field, field <> "_source"]), [issue | issues]}

              _ ->
                acc
            end

          _ ->
            acc
        end
      end)

    {clean, Enum.reverse(issues)}
  end

  def put_invalid_realized_feedback_sections(row, []), do: row

  def put_invalid_realized_feedback_sections(row, invalid_sections) do
    reason = invalid_realized_feedback_input_reason(invalid_sections)

    context =
      row
      |> Map.get("realized_activity_context", %{})
      |> Map.put("invalid_realized_feedback_input", true)
      |> Map.put("invalid_realized_feedback_input_reason", reason)
      |> Map.put("invalid_realized_feedback_sections", invalid_sections)

    row
    |> Map.put("invalid_realized_feedback_input", true)
    |> Map.put("invalid_realized_feedback_input_reason", reason)
    |> Map.put("invalid_realized_feedback_sections", invalid_sections)
    |> Map.put("realized_activity_context", context)
  end

  defp invalid_realized_feedback_input_reason(invalid_sections) do
    if Enum.all?(
         invalid_sections,
         &(&1["reason"] == "entry_must_be_unit_interval_number")
       ) do
      "realized_feedback_unit_interval_sections_invalid"
    else
      "realized_feedback_sections_invalid"
    end
  end
end
