defmodule Orbital.MissionAnalysis.ResourceReplayCase do
  @moduledoc false
  alias Orbital.MissionAnalysis.{BatteryReplayCase, SolarCases, ThermalFixture, TimelineCase}
  alias Orbital.MissionAnalysis.Resource.{Battery, Runner, ThermalNetwork}

  def inputs(kind, compact, opts \\ []) do
    linked = kind not in [:energy, :fixed]
    stop = opts[:stop] || 100.0
    temp = if kind == :outside, do: 319.9, else: 298.0

    heater = %{
      "id" => "strip",
      "node" => "wing",
      "on_k" => 298.0,
      "off_k" => 298.5,
      "power_w" => 0.5,
      "initially_on" => false
    }

    net =
      ThermalFixture.config(
        [
          Map.put(ThermalFixture.node("wing", temp), "operating", [200, opts[:hot] || 340]),
          ThermalFixture.node("bus", 280.0)
        ],
        []
      )
      |> Map.merge(%{"battery_resource_id" => "power", "heaters" => [heater]})

    net = if linked, do: Map.put(net, "battery_node", "wing"), else: net
    thermal = ThermalFixture.model("network", ThermalNetwork, net)

    config =
      if kind == :energy do
        BatteryReplayCase.config(:energy)
      else
        BatteryReplayCase.config(:circuit)
        |> put_in(["cell", "entropy_v_k"], [0.001, 0.001])
        |> Map.put(
          "max_depth_of_discharge",
          if(kind == :reserve, do: 0.3, else: 1.0 - (opts[:reserve] || 0.5))
        )
      end

    config = if linked, do: Map.delete(config, "temperature_k"), else: config

    generation =
      if kind == :solar do
        SolarCases.electrical(:mppt, [1, 0.18], true)
        |> put_in(["electrical", "channels", Access.at(0), "conversion_efficiency"], 0.2)
      else
        %{"kind" => "constant", "power_w" => 1}
      end

    config = Map.merge(config, %{"generation" => generation, "phase_load_w" => %{"hold" => 0.25}})
    {:ok, s, ass} = Battery.prepare(nil, SolarCases.scene(), config)

    power = %{
      id: "power",
      module: Battery,
      session: s,
      initial: Battery.initial(s),
      assumptions: ass,
      boundary_status: :complete
    }

    segment =
      ThermalFixture.segment(0.0, stop, 1.0)
      |> put_in([:mode, "parameters"], %{
        "power_load_w" => 1,
        "network_heat_w" => %{"wing" => 1.0},
        "network_rejection_w_k" => %{},
        "network_operating" => ["wing"],
        "data_rate_bit_s" => 3,
        "downlink_rate_cap_bit_s" => 2,
        "delivery_rate_bit_s" => opts[:required] || 0
      })

    recorder =
      TimelineCase.config(100_000, 8, 6, 4)
      |> Map.put("downlink_contacts", [TimelineCase.contact(0.0, stop, "pass")])

    [asset, segments, edges, [memory], policy, _, cache, false] =
      TimelineCase.inputs([segment], compact, 10.0, recorder)

    sample = fn _, t ->
      x = if t < (opts[:eclipse] || stop), do: 2, else: -2

      if opts[:fail] && t > opts[:fail],
        do: {:error, :missing_state},
        else: {:ok, SolarCases.input({x, 0, 0}, {1, 0, 0, 0}, t).spacecraft_state}
    end

    models = [thermal, power, memory]
    ThermalNetwork.validate_pairs!(models)
    cache = put_in(cache.resource.policy.max_evaluations, opts[:budget] || 100_001)

    [
      asset,
      segments,
      edges,
      models,
      policy,
      sample,
      Map.put(cache, :resource_state_at, sample),
      false
    ]
  end

  def run(args) do
    {:ok, report, cache} = apply(Runner, :sampled, args)
    {report, cache.resource.evaluations}
  catch
    {:resource_evaluation_failed, reason, ctx} -> {:error, reason, ctx.resource.evaluations}
  end

  @source Path.expand("../../../../examples/resource_replay_consumer/src", __DIR__)
  def cases do
    for line <- File.stream!(Path.join(@source, "cases.txt")),
        not String.starts_with?(line, "#") do
      [name, eclipse, hot, required, reserve, issue] = String.split(line)

      number = fn s ->
        {x, ""} = Float.parse(s)
        x
      end

      {name,
       [
         eclipse: number.(eclipse),
         hot: number.(hot),
         required: number.(required),
         reserve: number.(reserve),
         issue: issue
       ]}
    end
  end

  def reference(name) do
    light = if name == "eclipse", do: "eclipse", else: "nominal"

    for line <- File.stream!(Path.join(@source, "reference.txt")),
        String.starts_with?(line, light) do
      [_, start, g, soc, v, j, k, latch] = String.split(line)
      {Enum.map([start, g, soc, v, j, k], &String.to_float/1), latch == "true"}
    end
  end

  def worker(kind, opts) do
    alias Orbital.MissionAnalysis.{Budget, ReportData}
    args = inputs(kind, false, opts)
    table = :ets.new(:charges, [:set, :public])
    {:ok, bank} = Budget.Leases.start_link(table, 10_000, %{"resource" => 10_000})

    try do
      {{report, count}, stats} =
        Budget.with_worker_counters({:leases, bank}, fn ->
          Budget.with_stage_times(fn -> run(args) end)
        end)

      ^count = :ets.lookup_element(table, "resource", 2)
      digest = Orbital.Artifact.Encoding.content_digest(ReportData.encode(report))

      result =
        {report, digest, count,
         Map.take(stats, ~w(electrothermal_rows recorder_native_prepared thermal_scalar))}

      if opts[:hold] do
        Process.register(self(), :paired_result_ready)

        receive do
          :publish -> result
        after
          15_000 -> raise "publication timed out"
        end
      else
        result
      end
    after
      GenServer.stop(bank)
      :ets.delete(table)
    end
  end

  def ready?, do: is_pid(Process.whereis(:paired_result_ready))
  def publish, do: send(:paired_result_ready, :publish)
end
