defmodule OrbitalDynamics.CampaignEvidence.Families.Freshness.Provenance do
  @moduledoc """
  The provenance stage of the freshness family (see `OrbitalDynamics.CampaignEvidence.Families.Provenance`).
  """

  @doc "The provenance declaration."
  def declaration do
    %{
      key: "freshness_report",
      name: "freshness",
      replay: %{
        contract: "freshness_report.v1",
        assumptions: [:import_approval],
        steps: [
          {:copy,
           [
             {"stale_reason_count", :integer},
             {"unknown_reason_count", :integer},
             {"status_counts", :map},
             {"stale_reason_counts", :map},
             {"unknown_reason_counts", :map},
             {"stale_reasons", :list},
             {"unknown_reasons", :list}
           ]}
        ],
        flags: [
          {"branch_local_stale_pressure", status_pressure("stale")},
          {"branch_local_unknown_pressure", status_pressure("unknown")},
          {"branch_local_freshness_pressure",
           [{:flag, "branch_local_stale_pressure"}, {:flag, "branch_local_unknown_pressure"}]}
        ]
      },
      projection: %{
        prefix: "source_report_freshness_",
        branch: true,
        identity: true,
        flags: ~w(
          branch_local_stale_pressure branch_local_unknown_pressure branch_local_freshness_pressure
        ),
        fields: [
          {"status_counts", :merge_count_maps},
          {"stale_reason_count", :count},
          {"stale_reasons", :merge_string_lists},
          {"stale_reason_counts", :merge_count_maps},
          {"unknown_reason_count", :count},
          {"unknown_reasons", :merge_string_lists},
          {"unknown_reason_counts", :merge_count_maps}
        ]
      }
    }
  end

  # `status` ("stale" or "unknown") appears in the status counts or its reasons.
  defp status_pressure(status) do
    [
      {:positive_at, "status_counts", status},
      {:positive, status <> "_reason_count"},
      {:nonempty_list, status <> "_reasons"},
      {:nonempty_map, status <> "_reason_counts"}
    ]
  end
end
