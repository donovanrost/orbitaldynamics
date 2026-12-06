defmodule Orbital.CampaignEvidence.CandidateRefresh.SourceReportSummary.Common.Direction do
  @moduledoc """
  Canonical contact direction names.

  Reports spell directions many ways ("DL", "down-link", :downlink, "S-band
  command"). `normalize/1` turns any of them into one of `"command"`, `"uplink"`,
  `"downlink"`, `"tracking"`, `"health_check"` or `"contact"`; unknown spellings
  are kept as their normalized token.
  """

  alias Orbital.Activity.ContactDirection

  alias Orbital.CampaignEvidence.CandidateRefresh.SourceReportSummary.Common.EncodedValue

  @aliases ContactDirection.lookup_table()

  @doc """
  Normalizes a direction: trimmed, downcased, whitespace and dashes as `_`, then
  aliased. `nil`, `""` and `"nil"` give `nil`. Raises `FunctionClauseError` for
  values that do not encode to a string (numbers, maps, lists).
  """
  def normalize(direction) when direction in [nil, ""], do: nil

  def normalize(direction) do
    direction
    |> EncodedValue.value()
    |> String.trim()
    |> String.downcase()
    |> String.replace(~r/[\s-]+/, "_")
    |> case do
      token when is_map_key(@aliases, token) -> Map.fetch!(@aliases, token)
      token when token in ["nil", ""] -> nil
      token -> token
    end
  end
end
