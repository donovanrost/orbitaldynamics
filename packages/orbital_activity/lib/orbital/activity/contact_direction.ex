defmodule Orbital.Foundation.ContactDirection do
  @moduledoc """
  Contact direction vocabulary shared by communications planning, activities,
  resource planning and candidate refresh.

  The canonical directions are `"downlink"`, `"uplink"`, `"command"`, `"tracking"`
  and `"health_check"`. Providers spell them many ways; `aliases/0` maps each
  alternative spelling (already trimmed, downcased and with whitespace and dashes
  turned into `_`) to its canonical direction.
  """

  @aliases %{
    "cmd" => "command",
    "commanding" => "command",
    "commands" => "command",
    "sband_command" => "command",
    "s_band_command" => "command",
    "up" => "uplink",
    "up_link" => "uplink",
    "dl" => "downlink",
    "down" => "downlink",
    "downlinking" => "downlink",
    "down_link" => "downlink",
    "track" => "tracking",
    "track_ing" => "tracking",
    "tracking_pass" => "tracking",
    "health" => "health_check",
    "healthcheck" => "health_check",
    "health_check_window" => "health_check"
  }

  # Names that are already canonical, listed in the published lookup table.
  @canonical_entries ~w(uplink downlink tracking health_check contact)

  @doc "Alternative spellings mapped to their canonical direction."
  def aliases, do: @aliases

  @doc """
  `aliases/0` plus identity entries for the canonical names, as published in
  capability descriptors that list every recognized direction token.
  """
  def lookup_table, do: Map.merge(@aliases, Map.new(@canonical_entries, &{&1, &1}))

  @doc "Alternative spellings mapped to canonical directions as atoms."
  def atom_aliases,
    do: Map.new(@aliases, fn {token, direction} -> {token, String.to_atom(direction)} end)
end
