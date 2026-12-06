defmodule OrbitalDynamics.CampaignEvidence.Families.Freshness.Summary do
  @moduledoc """
  The summary declaration of the `freshness_report.v1` reports of a candidate refresh (see
  `Orbital.Lineage.Summary`).
  """

  alias Orbital.Lineage.Aggregate

  @doc "The summary declaration."
  def declaration do
    %{
      header: %{contract: {:constant, "freshness_report.v1"}, trust: :report, counts: false},
      steps: [
        {:put, "row_count", &length/1},
        {:fields,
         [{"status_counts", {:or_empty, :count_maps}, &status/1}] ++
           Enum.flat_map(~w(stale unknown), &reason_fields/1)}
      ]
    }
  end

  defp status(report) do
    case report["status"] || report["freshness_status"] do
      status when status in [nil, ""] -> nil
      status -> %{status => 1}
    end
  end

  # The reasons a report lists, then those it counts.
  defp reason_fields(kind) do
    [
      {"#{kind}_reason_count", :sum_count, &length(reasons(&1, kind))},
      {"#{kind}_reasons", :strings, &reasons(&1, kind)},
      {"#{kind}_reason_counts", :count_maps, &Aggregate.token_frequencies(reasons(&1, kind))}
    ]
  end

  defp reasons(report, kind) do
    list(report["#{kind}_reasons"]) ++ Map.keys(report["#{kind}_reason_counts"] || %{})
  end

  defp list(values) when is_list(values), do: values
  defp list(_values), do: []
end
