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
          Map.put(ThermalFixture.node("wing", temp), "operating", [200, 340]),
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
        |> Map.put("max_depth_of_discharge", if(kind == :reserve, do: 0.3, else: 0.5))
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
        "delivery_rate_bit_s" => 0
      })

    recorder =
      TimelineCase.config(100_000, 8, 6, 4)
      |> Map.put("downlink_contacts", [TimelineCase.contact(0.0, stop, "pass")])

    [asset, segments, edges, [memory], policy, _, cache, false] =
      TimelineCase.inputs([segment], compact, 10.0, recorder)

    sample = fn _, t ->
      if opts[:fail] && t > opts[:fail],
        do: {:error, :missing_state},
        else: {:ok, SolarCases.input({2, 0, 0}, {1, 0, 0, 0}, t).spacecraft_state}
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
end
