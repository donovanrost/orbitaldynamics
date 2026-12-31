defmodule SearchReplay do
  @moduledoc false
  alias Orbital.Campaign.Planner
  alias Planner.LocalSearchSupport, as: Support
  alias Orbital.Optimization.{LocalSearch, LocalSearchCertificate}
  alias Orbital.Optimization.Search.{Grid, Local}
  alias Orbital.Studies.Manifest

  def certificate(budget, module \\ LocalSearchCertificate) do
    ids = ~w(local:seed local:x:decrease local:x:increase)

    evidence =
      Map.new(ids, fn id ->
        {id, %{"id" => "source:" <> id, "revision" => "v1", "payload" => %{"id" => id}}}
      end)

    parent = self()
    tag = make_ref()

    evaluate = fn %{"x" => x}, _ ->
      send(parent, {tag, x})
      %{"score_terms" => %{"value" => x}, "eligible" => true, "rejection_reasons" => []}
    end

    args = [
      %{"x" => 1},
      evidence,
      evaluate,
      [steps: %{"x" => 1}, id_prefix: "local", evaluation_budget: budget]
    ]

    %{"budget_used" => ^budget} = cert = apply(module, :build, args)
    {:ok, report} = apply(module, :verify, [cert | args])
    expected = Enum.take([1, 0, 2], budget)

    for x <- expected ++ expected do
      receive do
        {^tag, actual} -> ^x = actual
      after
        1000 -> raise "missing evaluation"
      end
    end

    receive do
      {^tag, _} -> raise "duplicate evaluation"
    after
      0 -> {cert, report}
    end
  end

  def campaign(step \\ 1.0) do
    steps = %{"target_value_weight" => step}
    alternatives = Support.alternatives(steps: steps)

    search =
      Support.local_search(%{
        "steps" => steps,
        "hard_feasibility" => Support.hard_feasibility(alternatives: alternatives)
      })

    Planner.build_with_local_search(Support.result_set(),
      campaign: Support.campaign(),
      generated_at: Support.generated_at(),
      local_search: search
    )
  end

  def differential do
    :rand.seed(:exsss, {19, 23, 37})

    for _ <- 1..300 do
      seed =
        Map.new(1..:rand.uniform(32), fn i ->
          {"p#{i}",
           Enum.random([
             :rand.uniform(100),
             :rand.uniform(),
             -0.0,
             1.0e16,
             9_007_199_254_740_993,
             -9_223_372_036_854_775_808
           ])}
        end)

      steps =
        Map.new(seed, fn {k, _} -> {k, Enum.random([1, 1.0, 0.25, 9_223_372_036_854_775_807])} end)

      bounds =
        Map.new(seed, fn {k, v} ->
          {k, Enum.random([{v, v}, {v, 1.0e30}, {-1.0e30, v}, {-1.0e30, 1.0e30}])}
        end)

      seed = Map.merge(seed, %{"wide" => Integer.pow(2, 130), "zero" => -0.0, "fixed" => 7})
      bounds = Map.put(bounds, "fixed", {7, 7.0})
      opts = [steps: steps, bounds: bounds, max_alternatives: :rand.uniform(65)]
      expected = Local.Reference.neighborhood(seed, opts)
      ^expected = Local.neighborhood(seed, opts)
    end

    :ok
  end

  def identity do
    {MissionReplay.Worker.identity(), __MODULE__.module_info(:md5), Local.module_info(:md5),
     LocalSearch.Native.profile()}
  end

  defp grid do
    path = Path.expand("../../studies/raise_apogee_search.json", __DIR__)
    {:ok, manifest} = Manifest.from_file(path)
    scenarios = manifest.study.scenarios

    paged =
      Grid.impulsive_burn_grid(hd(scenarios),
        burn_epoch_s: Enum.to_list(1..64),
        delta_v_km_s: List.duplicate({0, 1, 0}, 65)
      )

    {scenarios, :crypto.hash(:sha256, :erlang.term_to_binary(paged, [:deterministic]))}
  end

  def run(budget, barrier) do
    {cert, report} = certificate(budget)

    search =
      LocalSearch.explainable(%{x: 1}, fn %{"x" => x} -> %{value: x} end,
        steps: %{x: 1},
        objective_direction: :maximize
      )

    "local:x:increase" = search["selected_id"]

    result = %{
      budget: budget,
      cert: cert,
      report: report,
      search: search,
      plan: campaign(),
      grid: grid()
    }

    if barrier do
      send(barrier, {:ready, budget, self()})

      receive do
        :publish -> :ok
      after
        15_000 -> raise "publication timeout"
      end
    end

    result
  end
end
