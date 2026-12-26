defmodule Orbital.Timeline.Feedback.FeedbackAggregation do
  @moduledoc false

  alias Orbital.Timeline.Feedback.{ArtifactValue, RealizedIdentity}

  @stable_id_validation Orbital.Artifact.StableIdValidation
  @identity_fields ~w(activity_id ground_station_id target_id spacecraft_id resource_id)

  def excluded?(%{"operational_feedback_excluded" => true}), do: true
  def excluded?(%{} = row), do: invalid_identity?(row)
  def excluded?(_row), do: false

  def stable_identifier(value) do
    value
    |> ArtifactValue.stringify_scalar()
    |> RealizedIdentity.stable_value(@stable_id_validation)
  end

  defp invalid_identity?(row) do
    Enum.any?(@identity_fields, fn field ->
      case Map.get(row, field) do
        value when value in [nil, ""] -> false
        value -> is_nil(stable_identifier(value))
      end
    end)
  end
end
