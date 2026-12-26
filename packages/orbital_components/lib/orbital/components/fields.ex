defmodule Orbital.Components.Fields do
  @moduledoc false
  @external_resource Path.expand("../../../priv/units.txt", __DIR__)
  @units File.read!(@external_resource) |> String.split()
  def units, do: @units
  def text, do: {:string, pattern: "\\S"}
  def stem_pattern, do: "^[a-z][a-z0-9]*(?:_[a-z0-9]+)*(?![\\s\\S])"
  def stem, do: {:string, pattern: stem_pattern()}
  def record_id, do: {:string, pattern: "^[a-zA-Z0-9_-]+(?:\\.[a-zA-Z0-9_-]+)+(?![\\s\\S])"}
  def sha, do: {:string, pattern: Orbital.Artifact.Patterns.sha256()}
  def date, do: {:string, pattern: "^[0-9]{4}-[0-9]{2}-[0-9]{2}(?![\\s\\S])"}

  def check_date(value, path) do
    case is_binary(value) and Date.from_iso8601(value) do
      {:ok, _} -> []
      _ -> [Orbital.Artifact.Spec.issue(path, "must be a calendar date")]
    end
  end
end
