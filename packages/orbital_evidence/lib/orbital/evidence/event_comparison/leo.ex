defmodule Orbital.Evidence.EventComparison.Leo do
  @moduledoc "Boundary adapters for the frozen six-hour LEO comparisons."
  alias Orbital.Evidence.EventComparison
  alias EventComparison.Event
  alias Orbital.Foundation.Epoch

  def compare(kind, reference, observed, tolerance, rationale, options \\ %{}) do
    policy =
      Map.merge(
        %{"absolute_s" => tolerance, "rationale" => rationale, "pairing_bound_s" => 10.0},
        options
      )

    EventComparison.compare(
      rows(kind, reference, :reference),
      rows(kind, observed, :observed),
      %{kind => policy},
      {0, 21600},
      "TDB_J2000_RELATIVE_SECONDS"
    )
  end

  defp rows(kind, rows, side) when is_list(rows) do
    Enum.map(rows, fn
      %Event{} = event -> event
      %{"type" => type, "epoch_s" => t} when side == :reference -> event(kind, type, t)
      %{type: type, epoch_s: t} -> event(kind, type, t)
      _ -> :invalid
    end)
  end

  defp rows(_, _, _), do: :invalid

  defp event(kind, type, t) do
    direction =
      case {kind, type} do
        {"access", "aos"} -> :entry
        {"access", "los"} -> :exit
        {"eclipse", "ingress"} -> :entry
        {"eclipse", "egress"} -> :exit
        _ -> :invalid
      end

    %Event{kind: kind, direction: direction, epoch_s: t}
  end

  def boundaries(kind, windows) do
    for w <- windows,
        {direction, epoch, key, clip} <- [
          {:entry, w.starts_at, :start_boundary_detail, :start},
          {:exit, w.ends_at, :end_boundary_detail, :end}
        ] do
      detail = Map.fetch!(w.metadata, key)

      truncated =
        if detail[:interpolation] == :clipped_to_sample or detail["kind"] == "scan_or_search_clip",
          do: clip

      bracket =
        case detail do
          %{"bracket_start_s" => a, "bracket_end_s" => b} -> {a, b}
          _ -> nil
        end

      %Event{
        kind: kind,
        direction: direction,
        epoch_s: Epoch.to_seconds(epoch),
        bracket_s: bracket,
        truncated: truncated
      }
    end
  end

  def benchmark(kind, truth, windows) do
    {:ok, report} =
      compare(
        kind,
        truth,
        boundaries(kind, windows),
        1.0,
        "Diagnostic one-second budget for sampled and dense boundary comparisons."
      )

    rule = report["rules"][kind]
    [] = rule["missing"]
    [] = rule["extra"]
    rule["pairs"]
  end
end
