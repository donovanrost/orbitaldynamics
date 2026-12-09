defmodule Orbital.Astro.ReferenceData.Finding do
  @moduledoc "One reference-data measurement and the disposition selected by study policy."
  @enforce_keys [:check, :kind, :ref, :measurement, :outcome]
  defstruct @enforce_keys ++ [:limit]

  @type outcome :: :pass | :allow | :warn | :fail

  @spec action(String.t()) :: :allow | :warn | :fail
  def action("allow"), do: :allow
  def action("warn"), do: :warn
  def action("fail"), do: :fail

  def to_map(finding), do: finding |> Map.from_struct() |> Map.reject(fn {_, v} -> is_nil(v) end)
end
