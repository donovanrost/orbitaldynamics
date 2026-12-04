defmodule OrbitalDynamics.CandidateRefresh.SourceReportSummary.Common.Direction do
  @moduledoc """
  Canonical contact direction names.

  Reports spell directions many ways ("DL", "down-link", :downlink, "S-band
  command"). `normalize/1` turns any of them into one of `"command"`, `"uplink"`,
  `"downlink"`, `"tracking"`, `"health_check"` or `"contact"`; unknown spellings
  are kept as their normalized token.
  """

  alias OrbitalDynamics.CandidateRefresh.SourceReportSummary.Common.EncodedValue

  @aliases %{
    "cmd" => "command",
    "commanding" => "command",
    "commands" => "command",
    "sband_command" => "command",
    "s_band_command" => "command",
    "uplink" => "uplink",
    "up" => "uplink",
    "up_link" => "uplink",
    "dl" => "downlink",
    "down" => "downlink",
    "downlinking" => "downlink",
    "downlink" => "downlink",
    "down_link" => "downlink",
    "tracking" => "tracking",
    "track" => "tracking",
    "track_ing" => "tracking",
    "tracking_pass" => "tracking",
    "health" => "health_check",
    "health_check" => "health_check",
    "healthcheck" => "health_check",
    "health_check_window" => "health_check",
    "contact" => "contact"
  }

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
