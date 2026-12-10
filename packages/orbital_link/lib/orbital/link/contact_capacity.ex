defmodule Orbital.Link.ContactCapacity do
  @moduledoc "Capacity evidence in priority order: integrated pass, then historical point budget."
  alias Orbital.Link.{DownlinkLinkBudget, PassCapacity}

  def evidence(contact) do
    PassCapacity.evidence_for_contact(contact) || point_evidence(contact)
  end

  defp point_evidence(c)
       when is_map_key(c, "downlink_link_budget") or is_map_key(c, :downlink_link_budget),
       do: DownlinkLinkBudget.evidence_for_contact(c)

  defp point_evidence(_), do: nil

  def volume_mb(%{"schema_contract" => "downlink_pass_capacity.v1", "supported_bits" => bits}),
    do: bits / Orbital.Foundation.Units.bits_per_megabyte()

  def volume_mb(%{"derived" => d}), do: d["supported_volume_mb"]
  def volume_mb(nil), do: nil

  def supported_volume_mb(contact), do: contact |> evidence() |> volume_mb()

  def supported_data_rate_bps(contact), do: contact |> evidence() |> rate_bps()

  def rate_bps(evidence) do
    case evidence do
      %{"supported_bits" => bits, "contact_binding" => binding} -> bits / binding["duration_s"]
      %{"derived" => d} -> d["supported_data_rate_bps"]
      nil -> nil
    end
  end
end
