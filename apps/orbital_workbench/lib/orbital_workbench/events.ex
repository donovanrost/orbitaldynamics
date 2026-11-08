defmodule OrbitalWorkbench.Events do
  @moduledoc """
  Orbital and operational events for a run, in one shape regardless of where they come from.

  Each adapter wraps one library detector (or one kind of declared input) and returns
  events as plain maps:

      %{"type" => "eclipse", "asset" => "demo-1", "station" => nil, "target" => nil,
        "start" => 820497600.0, "end" => 820499100.0 | nil, "direction" => nil,
        "uncertainty_s" => 0.001, "attrs" => %{}}

  `"end"` is nil for instants. Alongside the events, the run stores a catalog entry per
  type describing its shape (interval or instant), its subject (spacecraft, spacecraft and
  station, target, request or mission), whether it was computed or declared, and the
  engine's known limits. The client renders from the catalog, so a new event type needs an
  adapter here and no UI code.

  A failing adapter never fails the run: its catalog entry records the failure instead.
  """
  require Logger

  alias OrbitalWorkbench.Events.{
    Eclipse,
    EquatorCrossings,
    CommandContacts,
    StationContacts,
    TargetDarkness,
    TargetVisibility
  }

  @adapters [
    Eclipse,
    EquatorCrossings,
    CommandContacts,
    StationContacts,
    TargetDarkness,
    TargetVisibility
  ]

  @doc "Adapters a study gets when its inputs do not choose."
  def adapters, do: @adapters

  @doc """
  Computes events for a prepared mission. `inputs["events"]`, when present, lists the
  type ids to compute; otherwise every applicable adapter runs.
  """
  def compute(prepared, inputs, adapters \\ @adapters) do
    context = %{
      prepared: prepared,
      inputs: inputs,
      epoch_s: get_in(inputs, ["mission", "epoch_s"])
    }

    wanted = inputs["events"]

    adapters
    |> Enum.filter(&(wanted == nil or &1.type()["id"] in wanted))
    |> Enum.filter(& &1.applies?(context))
    |> Enum.reduce(%{"types" => [], "events" => []}, fn adapter, acc ->
      type = adapter.type()

      {status, events} =
        case safely(adapter, context) do
          {:ok, events} ->
            {"complete", events}

          {:error, reason} ->
            Logger.warning("#{type["id"]} events failed: #{inspect(reason, limit: 8)}")
            {"failed", []}
        end

      entry = Map.merge(type, %{"status" => status, "count" => length(events)})
      %{acc | "types" => acc["types"] ++ [entry], "events" => acc["events"] ++ events}
    end)
  end

  defp safely(adapter, context) do
    adapter.events(context)
  rescue
    e -> {:error, Exception.message(e)}
  end

  @doc "Builds one event record; used by adapters so every event has every key."
  def event(type, fields) do
    Map.merge(
      %{
        "type" => type,
        "asset" => nil,
        "station" => nil,
        "target" => nil,
        "start" => nil,
        "end" => nil,
        "direction" => nil,
        "uncertainty_s" => nil,
        "attrs" => %{}
      },
      fields
    )
  end

  @doc "Library known-limit atoms as stable strings."
  def limits(list), do: Enum.map(list, &to_string/1)
end
