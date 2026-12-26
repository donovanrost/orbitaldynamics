defmodule Orbital.Activity.Timeline.Normalize.OrientationContext do
  @moduledoc false

  alias Orbital.Artifact.Encoding

  @inputs ~w(
    attitude_confidence attitude_error_deg attitude_mode attitude_model attitude_source
    attitude_status attitude_target_id boresight_axis look_angle_deg off_nadir_angle_deg pitch_deg
    pointing_confidence pointing_error_deg pointing_mode pointing_model pointing_source
    pointing_status pointing_target_id roll_deg sensor_axis slew_angle_deg slew_rate_deg_s yaw_deg
  ) |> Map.from_keys(true)

  def pointing(activity, stable_id_validation) do
    if Orbital.Activity.Timeline.Sparse.present?(activity, @inputs),
      do: project_pointing(activity, stable_id_validation),
      else: %{}
  end

  defp project_pointing(activity, stable_id_validation) do
    %{
      "pointing_mode" => first_scalar_string(activity, ["pointing_mode", "attitude_mode"]),
      "pointing_target_id" =>
        first_stable_identifier(
          activity,
          ["pointing_target_id", "attitude_target_id"],
          stable_id_validation
        ),
      "boresight_axis" => first_scalar_string(activity, ["boresight_axis", "sensor_axis"]),
      "off_nadir_angle_deg" => first_number(activity, ["off_nadir_angle_deg", "look_angle_deg"]),
      "slew_angle_deg" => first_number(activity, ["slew_angle_deg"]),
      "slew_rate_deg_s" => first_number(activity, ["slew_rate_deg_s"]),
      "pointing_error_deg" =>
        first_number(activity, ["pointing_error_deg", "attitude_error_deg"]),
      "pointing_status" => first_scalar_string(activity, ["pointing_status", "attitude_status"]),
      "pointing_model" => first_scalar_string(activity, ["pointing_model", "attitude_model"]),
      "pointing_source" => first_scalar_string(activity, ["pointing_source", "attitude_source"]),
      "pointing_confidence" =>
        first_number(activity, ["pointing_confidence", "attitude_confidence"])
    }
    |> Encoding.compact_map()
  end

  def attitude(activity, stable_id_validation) do
    if Orbital.Activity.Timeline.Sparse.present?(activity, @inputs),
      do: project_attitude(activity, stable_id_validation),
      else: %{}
  end

  defp project_attitude(activity, stable_id_validation) do
    %{
      "attitude_mode" => first_scalar_string(activity, ["attitude_mode"]),
      "attitude_target_id" =>
        first_stable_identifier(activity, ["attitude_target_id"], stable_id_validation),
      "roll_deg" => first_number(activity, ["roll_deg"]),
      "pitch_deg" => first_number(activity, ["pitch_deg"]),
      "yaw_deg" => first_number(activity, ["yaw_deg"]),
      "attitude_error_deg" => first_number(activity, ["attitude_error_deg"]),
      "attitude_status" => first_scalar_string(activity, ["attitude_status"]),
      "attitude_model" => first_scalar_string(activity, ["attitude_model"]),
      "attitude_source" => first_scalar_string(activity, ["attitude_source"]),
      "attitude_confidence" => first_number(activity, ["attitude_confidence"])
    }
    |> Encoding.compact_map()
  end

  defp first_stable_identifier(activity, keys, stable_id_validation) do
    Orbital.Activity.Timeline.Normalize.FieldValuePolicy.first_stable_identifier(
      activity,
      keys,
      &Orbital.Activity.Timeline.Rows.valid?(&1, stable_id_validation)
    )
  end

  defp first_scalar_string(activity, keys) do
    Orbital.Activity.Timeline.Normalize.FieldValuePolicy.first_scalar_string(activity, keys)
  end

  defp first_number(activity, keys) do
    Orbital.Activity.Timeline.Normalize.FieldValuePolicy.first_number(
      activity,
      keys
    )
  end
end
