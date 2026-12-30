defmodule Orbital.MissionAnalysis.BatteryReplayCase do
  @moduledoc false
  alias Orbital.MissionAnalysis.{Budget, CircuitFixture, ReportData}
  alias Orbital.MissionAnalysis.Resource.{Battery, Runner}
  alias Orbital.Foundation.{Epoch, Frame}

  defmodule Callback do
    @moduledoc false
    alias Orbital.MissionAnalysis.Resource.Generation.Declared
    def id, do: "test.battery.scalar"
    defdelegate prepare(asset, context, config), to: Declared
    defdelegate boundaries(session), to: Declared
    defdelegate evaluate(input, session), to: Declared
  end

  def config(:energy),
    do: %{
      "capacity_wh" => 100,
      "initial_wh" => 50,
      "reserve_wh" => 20,
      "charge_efficiency" => 0.9,
      "discharge_efficiency" => 0.8,
      "phase_load_w" => %{"activity" => 0},
      "generation" => %{"kind" => "constant", "power_w" => 0}
    }

  def config(:circuit),
    do:
      put_in(CircuitFixture.config(), ["cell", "rc"], %{
        "capacitance_f" => 600,
        "resistance_ohm" => [0.1, 0.05, 0.05]
      })

  def interval(a, b, l) do
    {%{
       start: a,
       stop: b,
       scope: "test",
       phase: "activity",
       mode: %{"name" => "test", "parameters" => %{"power_load_w" => l}},
       profile: Orbital.Attitude.Profile.hold(a, b, {1, 0, 0, 0})
     }, a, b}
  end

  def run(kind, compact, fail_at \\ nil, options \\ []) do
    first =
      case kind do
        :energy ->
          [{0, 1800, 30, 10}, {1800, 5400, 0, 40}, {5400, 9000, 0, 40}, {9000, 12600, 200, 0}]

        :circuit ->
          [{0, 30, 0, 10}]
      end

    stop = elem(List.last(first), 1)
    rows = first ++ for i <- 0..15, do: {stop + i, stop + i + 1, 0, 0}

    gen = %{
      "kind" => "piecewise_constant",
      "intervals" =>
        for {a, b, g, _} <- rows do
          %{"starts_at_s" => a, "ends_at_s" => b, "power_w" => g}
        end
    }

    gen = if options[:gap], do: update_in(gen["intervals"], &List.delete_at(&1, 1)), else: gen
    config = Map.merge(config(kind), Keyword.get(options, :config, %{}))
    config = Map.put(config, "generation", gen)

    {:ok, s, ass} =
      if options[:scalar] do
        Battery.prepare_with_generation(nil, nil, config, {Callback, gen})
      else
        Battery.prepare(nil, nil, config)
      end

    model = %{
      module: Battery,
      id: "battery",
      session: s,
      assumptions: ass,
      initial: Battery.initial(s),
      boundary_status: :complete
    }

    segments = for {a, b, _, l} <- rows, do: elem(interval(a, b, l), 0)

    p = %{
      horizon: %{start: Epoch.new!(0, :tai), stop: Epoch.new!(stop + 16, :tai)},
      resources: %{
        compact_replay: compact,
        sample_steps_s: [3600],
        max_evaluations: Keyword.get(options, :budget, 1000),
        max_intervals_per_asset: 1000
      }
    }

    cache = %{resource: %{evaluations: 0, policy: p.resources}}

    state = fn _, t ->
      if t == fail_at,
        do: {:error, :missing_sample},
        else: {:ok, %{frame: Frame.earth_inertial_j2000()}}
    end

    {{:ok, %{"models" => [%{"levels" => [level]}]}, ctx}, stages} =
      Budget.with_stage_times(fn ->
        Runner.sampled(nil, segments, Battery.boundaries(s), [model], p, state, cache, false)
      end)

    {ReportData.encode(level), ctx.resource.evaluations, stages["battery_declared_intervals"]}
  catch
    {:resource_evaluation_failed, reason, ctx} -> {:error, reason, ctx.resource.evaluations}
  end

  def hold(kind) do
    result = run(kind, false)
    Process.register(self(), :battery_result_ready)

    receive do
      :publish -> result
    after
      10000 -> raise "publish timeout"
    end
  end

  def ready?, do: is_pid(Process.whereis(:battery_result_ready))
  def publish, do: send(:battery_result_ready, :publish)
end
