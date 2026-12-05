defmodule OrbitalDynamics.CampaignEvidence.Families.RefreshBudget.Provenance do
  @moduledoc """
  The provenance stage of the refresh budget family (see `OrbitalDynamics.CampaignEvidence.Families.Provenance`).
  """

  @counts ~w(
    input_candidate_count kept_candidate_count dropped_candidate_count
    invalid_candidate_limit_policy_count
  )
  @ids ~w(kept_candidate_ids dropped_candidate_ids)

  @doc "The provenance declaration."
  def declaration do
    %{
      key: "refresh_budget_report",
      name: "refresh_budget",
      replay: %{
        contract: "refresh_budget_report.v1",
        assumptions: [:import_approval],
        steps: [
          {:copy,
           Enum.map(@counts, &{&1, :integer}) ++
             [{"invalid_candidate_limit_policy_reason_counts", :map}]},
          {:fun, &candidate_ids/2}
        ],
        flags: [
          {:dropped,
           [{:positive, "dropped_candidate_count"}, {:nonempty_list, "dropped_candidate_ids"}]},
          {:invalid_limit,
           [
             {:positive, "invalid_candidate_limit_policy_count"},
             {:nonempty_map, "invalid_candidate_limit_policy_reason_counts"}
           ]},
          {:applied, [{:flag, :dropped}, {:fun, &limit_applied?/1}]},
          {"branch_local_budget_pressure",
           [{:flag, :dropped}, {:flag, :invalid_limit}, {:flag, :applied}]},
          {"branch_local_dropped_candidate_pressure", [{:flag, :dropped}]},
          {"branch_local_invalid_limit_pressure", [{:flag, :invalid_limit}]},
          {"branch_local_candidate_limit_applied", [{:flag, :applied}]}
        ]
      },
      projection: %{
        prefix: "source_report_refresh_budget_",
        branch: true,
        identity: true,
        flags: ~w(
          branch_local_budget_pressure branch_local_dropped_candidate_pressure
          branch_local_invalid_limit_pressure branch_local_candidate_limit_applied
        ),
        fields:
          Enum.map(@counts, &{&1, :count}) ++
            [{"invalid_candidate_limit_policy_reason_counts", :merge_count_maps}] ++
            Enum.map(@ids, &{&1, :merge_string_lists})
      }
    }
  end

  # An empty map stands for no ids.
  defp candidate_ids(summary, _fields) do
    Map.new(@ids, fn field ->
      case Map.get(summary, field, []) do
        %{} = ids when map_size(ids) == 0 -> {field, []}
        ids -> {field, ids}
      end
    end)
  end

  defp limit_applied?(fields),
    do:
      fields["input_candidate_count"] > 0 and
        fields["kept_candidate_count"] < fields["input_candidate_count"]
end
