defmodule Orbital.Activity.Timeline.Normalize.CommandAuthorityContext do
  @moduledoc false

  alias Orbital.Artifact.Encoding

  @inputs ~w(
    authority_granted authority_status command_authority_status command_authorized
    command_authorized? command_safety_checked command_safety_checked? command_safety_status
    required_authority required_escalation_authority safety_checked safety_status
  ) |> Map.from_keys(true)

  def build(activity) do
    if Orbital.Activity.Timeline.Sparse.present?(activity, @inputs),
      do: project(activity),
      else: %{}
  end

  defp project(activity) do
    %{
      "command_authority_status" =>
        first_scalar_string(activity, ["command_authority_status", "authority_status"]),
      "required_authority" =>
        first_scalar_string(activity, ["required_authority", "required_escalation_authority"]),
      "command_safety_status" =>
        first_scalar_string(activity, ["command_safety_status", "safety_status"]),
      "command_authorized" =>
        first_boolean(activity, ["command_authorized", "command_authorized?", "authority_granted"]),
      "command_safety_checked" =>
        first_boolean(activity, [
          "command_safety_checked",
          "command_safety_checked?",
          "safety_checked"
        ])
    }
    |> Encoding.compact_map()
  end

  defp first_scalar_string(activity, keys) do
    Orbital.Activity.Timeline.Normalize.FieldValuePolicy.first_scalar_string(activity, keys)
  end

  defp first_boolean(activity, keys) do
    Orbital.Activity.Timeline.Normalize.BooleanPolicy.first_boolean(activity, keys)
  end
end
