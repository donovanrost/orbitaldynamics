defmodule Orbital.Campaign.FeasibilityWorker do
  @moduledoc false
  alias Orbital.Campaign.Planner
  alias Orbital.Campaign.Planner.{HardFeasibility, LocalSearchSupport}
  alias Orbital.Optimization.LocalSearch

  def identity do
    modules =
      for module <- [HardFeasibility, HardFeasibility.Native, LocalSearch],
          do: module.module_info(:md5)

    library = :orbital_campaign |> :code.priv_dir() |> Path.join("feasibility.so") |> File.read!()
    {modules, :erlang.md5(library), Orbital.Optimization.RankingWorker.identity()}
  end

  def report(all_failed) do
    config = LocalSearchSupport.hard_feasibility(all_infeasible?: all_failed)

    Planner.build_with_local_search(LocalSearchSupport.result_set(),
      campaign: LocalSearchSupport.campaign(),
      generated_at: LocalSearchSupport.generated_at(),
      local_search: LocalSearchSupport.local_search(%{"hard_feasibility" => config})
    )
  end

  def boundaries do
    <<tiny::float>> = <<1::64>>
    alternatives = LocalSearchSupport.alternatives()

    config =
      LocalSearchSupport.hard_feasibility()
      |> LocalSearchSupport.update_candidate(
        hd(alternatives)["id"],
        &put_in(&1, ["downlink_threshold", "required_volume_mb"], tiny)
      )

    HardFeasibility.evaluate_batch(alternatives, HardFeasibility.prepare(config, alternatives))
  end

  # Same energy, potential net volume and objective inputs as the Cargo consumer.
  def opportunities(floor) do
    alias Orbital.Optimization.Search.Local
    alias Orbital.Resources.ResourceStateTrace
    opts = [steps: %{x: 1}, id_prefix: "collect"]
    alternatives = Local.neighborhood(%{x: 0}, opts)["alternatives"]
    config = LocalSearchSupport.hard_feasibility(alternatives: alternatives)

    config =
      Enum.reduce(Enum.zip(alternatives, [{60, 60}, {90, 20}, {120, 10}]), config, fn {a,
                                                                                       {at, cost}},
                                                                                      acc ->
        activities =
          for {id, t, used, generated} <- [{"collect", at, cost, 0}, {"charge", 240, 0, 50}] do
            %{
              id: id,
              type: id,
              starts_at_s: t,
              resource_effects: %{
                energy_consumed_wh: used,
                energy_generated_wh: generated,
                data_stored_mb: 0,
                data_removed_mb: 0
              }
            }
          end

        trace =
          ResourceStateTrace.trace(activities, LocalSearchSupport.initial_resource_summary(),
            provenance: %{resource_state_trace_revision: "r1"}
          )

        acc
        |> LocalSearchSupport.update_candidate(a["id"], fn c ->
          c
          |> Map.put("resource_state_trace", trace)
          |> put_in(["resource_threshold", "threshold"], floor)
          |> put_in(["downlink_threshold", "required_volume_mb"], 10)
          |> put_in(["downlink_threshold", "threshold"], 0.75)
        end)
        |> LocalSearchSupport.rebuild_registry(
          &put_in(&1, [a["id"], "resource_state_trace_id"], trace["id"])
        )
      end)

    LocalSearch.explainable(
      %{x: 0},
      fn p -> %{value: if(p["x"] == 0, do: 10, else: 9)} end,
      [feasibility: {HardFeasibility, config}] ++ opts
    )
  end

  def hold do
    result = report(false)
    Process.register(self(), :pending_campaign)

    receive do
      :publish -> result
    after
      15_000 -> raise "publication timed out"
    end
  end
end
