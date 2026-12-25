defmodule Orbital.Astro.ReferenceData.Finding do
  @moduledoc "One reference-data measurement and the disposition selected by study policy."
  @enforce_keys [:check, :kind, :ref, :measurement, :outcome]
  defstruct @enforce_keys ++ [:limit]

  @type outcome :: :pass | :allow | :warn | :fail

  @spec action(String.t()) :: :allow | :warn | :fail
  def action("allow"), do: :allow
  def action("warn"), do: :warn
  def action("fail"), do: :fail

  @doc "Disposition of a measurement against an optional age limit, inclusive at equality."
  def limit_outcome(value, %{"max_days" => max, "on_exceed" => action}) when value > max,
    do: action(action)

  def limit_outcome(_, _), do: :pass

  def to_map(finding), do: finding |> Map.from_struct() |> Map.reject(fn {_, v} -> is_nil(v) end)

  def limited(kind, ref, check, measurement, value, limit) do
    outcome =
      limit_outcome(value, limit)

    %__MODULE__{
      kind: kind,
      ref: ref,
      check: check,
      measurement: measurement,
      limit: limit,
      outcome: outcome
    }
  end
end
