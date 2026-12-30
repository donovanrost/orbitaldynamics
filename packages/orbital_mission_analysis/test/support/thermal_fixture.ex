defmodule Orbital.MissionAnalysis.ThermalFixture do
  @moduledoc false
  alias Orbital.MissionAnalysis.Resource.{Battery, Runner, ThermalNetwork}
  alias Orbital.Foundation.{Epoch, Frame}

  def node(id, t),
    do: %{
      "id" => id,
      "initial_temperature_k" => t,
      "heat_capacity_j_k" => 100.0,
      "survival" => [150, 500],
      "operating" => [200, 310]
    }

  def edge(a, b, g, r),
    do: %{"from" => a, "to" => b, "conductance_w_k" => g, "exchange_area_m2" => r}

  def config(nodes, edges),
    do: %{
      "nodes" => nodes,
      "couplings" => edges,
      "phase_heat_w" => %{"hold" => %{}},
      "heaters" => [],
      "surfaces" => [],
      "absolute_tolerance_k" => 1.0e-5,
      "max_substeps_per_interval" => 1024
    }

  def heater(c) do
    h = %{
      "id" => "strip",
      "node" => "a",
      "on_k" => 280,
      "off_k" => 285,
      "power_w" => 10,
      "initially_on" => false,
      "enabled_modes" => ["work"]
    }

    Map.merge(c, %{"battery_resource_id" => "power", "heaters" => [h]})
  end

  def model(id, m, c) do
    {:ok, s, a} = m.prepare(nil, nil, c)

    %{
      id: id,
      module: m,
      session: s,
      initial: m.initial(s),
      assumptions: a,
      boundary_status: :complete
    }
  end

  def models(c) do
    net = model("net", ThermalNetwork, c)

    if c["battery_resource_id"] do
      battery =
        model("power", Battery, %{
          "initial_wh" => 1000,
          "capacity_wh" => 1000,
          "reserve_wh" => 0,
          "charge_efficiency" => 1,
          "discharge_efficiency" => 1,
          "phase_load_w" => %{"hold" => 0},
          "generation" => %{"kind" => "constant", "power_w" => 0}
        })

      [net, battery]
    else
      [net]
    end
  end

  def segment(a, b, q, name \\ "work") do
    %{
      start: a,
      stop: b,
      phase: "hold",
      scope: "hold",
      profile: Orbital.Attitude.Profile.hold(a, b, [1, 0, 0, 0]),
      mode: %{
        "name" => name,
        "parameters" => %{
          "power_load_w" => 0.0,
          "network_heat_w" => %{"a" => q},
          "network_rejection_w_k" => %{},
          "network_operating" => ["b"]
        }
      }
    }
  end

  def run(models, segments, step, compact, opts \\ []) do
    a = hd(segments).start
    b = List.last(segments).stop

    resources = %{
      compact_replay: compact,
      max_evaluations: opts[:max] || 100_000,
      sample_steps_s: [step],
      max_intervals_per_asset: 10000
    }

    policy = %{
      resources: resources,
      horizon: %{start: Epoch.new!(a, :utc), stop: Epoch.new!(b, :utc)}
    }

    sample = opts[:sample] || fn _, _ -> {:ok, %{frame: Frame.earth_inertial_j2000()}} end

    cache = %{
      values: %{},
      evaluations: 0,
      resource: %{policy: resources, evaluations: 0},
      resource_state_at: sample,
      resource_mesh: opts[:mesh],
      resource_prefix: %{}
    }

    {:ok, r, c} =
      Runner.sampled(%{id: "probe"}, segments, [], models, policy, sample, cache, false)

    {r, c.resource.evaluations}
  end

  # Exercise the same lease wallet and settlement as a fleet worker. Each
  # isolated peer hosts its own bank so the test also works without epmd.
  def worker_run(args) do
    alias Orbital.MissionAnalysis.Budget
    table = :ets.new(:thermal_counts, [:set, :public])
    {:ok, bank} = Budget.Leases.start_link(table, 100_000, %{"resource" => 100_000})

    try do
      {result, stats} =
        Budget.with_worker_counters({:leases, bank}, fn ->
          Budget.with_stage_times(fn -> apply(__MODULE__, :run, args) end)
        end)

      {result, Map.get(stats, "thermal_batch_rows", 0), :ets.lookup_element(table, "resource", 2)}
    after
      GenServer.stop(bank)
      :ets.delete(table)
    end
  end

  def cases do
    a = node("a", 280)
    b = node("b", 280)

    hot =
      Map.merge(a, %{
        "initial_temperature_k" => 400,
        "sink" => %{"temperature_k" => 280, "conductance_w_k" => 1}
      })

    [
      {"pulse", config([hot, b], [edge("a", "b", 2, 0)]), [{1000, 0, "work"}]},
      {"radiation", config([a, b], [edge("a", "b", 1, 0.2)]),
       [{100, 40, "work"}, {60, 0, "work"}]},
      {"heater", heater(config([a, b], [])),
       [{0, 0, "work"}, {20, 0, "work"}, {10, 0, "idle"}, {30, 0, "work"}, {10, 5, "work"}]}
    ]
  end

  def reference do
    for {name, c, rows} <- cases(), reduce: [] do
      acc ->
        [net] = ThermalNetwork.pair(models(c))

        {lines, _} =
          Enum.map_reduce(rows, {net.initial, 0.0}, fn {dt, q, mode}, {s, t} ->
            i = Map.put(segment(t, t + dt, q, mode), :interval_start_s, t)
            {:ok, x, r} = ThermalNetwork.step(s, i, dt, net.session)
            h = x["thermal_history"]["b"]
            l = h["limits"]["thermal_b_operating_hot"]

            values = [
              name,
              t,
              t + dt,
              q,
              mode,
              x["temperature_k"]["a"],
              x["temperature_k"]["b"],
              r.metrics["accepted_steps"],
              r.metrics["solver_retries"],
              r.metrics["heater_load_w"],
              x["heaters"]["strip"] || false,
              h["min_k"],
              h["max_k"],
              l["first_crossing_s"],
              l["outside_s"],
              l["method"],
              r.metrics["integrated_rejected_heat_j"],
              x["heater_energy_j"]
            ]

            {Enum.join(values, " "), {x, t + dt}}
          end)

        acc ++ lines
    end
  end
end
