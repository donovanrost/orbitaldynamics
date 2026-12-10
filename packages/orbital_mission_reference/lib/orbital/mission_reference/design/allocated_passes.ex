defmodule Orbital.MissionReference.Design.AllocatedPasses do
  @moduledoc false
  alias Orbital.Link.PassCapacity

  def expand!(%{"allocated_passes" => wrapper} = values, asset, scale) do
    if Map.has_key?(values, "downlink_contacts"),
      do: raise(ArgumentError, "conflicting recorder contact inputs")

    unless is_map(wrapper) and wrapper["epoch_origin"] == "J2000" and
             is_binary(scale) and wrapper["time_scale"] == scale and
             is_binary(wrapper["source"]) and String.trim(wrapper["source"]) != "" and
             is_list(wrapper["contacts"]),
           do:
             raise(
               ArgumentError,
               "allocated passes require sourced J2000 epochs on the study time scale"
             )

    contacts = wrapper["contacts"]

    unless Enum.all?(contacts, &(&1["spacecraft_id"] == asset)),
      do: raise(ArgumentError, "pass spacecraft mismatch")

    rows = PassCapacity.recorder_rows(contacts)
    values |> Map.delete("allocated_passes") |> Map.put("downlink_contacts", rows)
  end

  def expand!(values, _, _), do: values
end
