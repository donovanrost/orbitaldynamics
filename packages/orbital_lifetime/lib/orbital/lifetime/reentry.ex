defmodule Orbital.Lifetime.Reentry do
  @moduledoc false
  alias Orbital.Astro.EarthOrientation.Timeline
  alias Orbital.Astro.Environment.NRLMSISE00.Native
  alias Orbital.Foundation.Arguments
  alias Orbital.Lifetime.{Decay, Weather}
  alias Orbital.Lifetime.Reentry.{Ensemble, Flight, Footprint}

  @keys ~w(epoch_s orbit mass_kg area_m2 drag_coefficient interface_km horizon_years handoff_loss_km cases uncertainty)
  def predict(input, opts) do
    unless is_map(input) and Map.keys(input) -- @keys == [],
      do: raise(ArgumentError, "unexpected reentry input")

    opts = Keyword.validate!(opts, [:backend, :weather, :forecast, :eop, :max_concurrency])
    c = config(input, opts)
    initial = Flight.initial(input["orbit"], c.epoch)

    contexts =
      Map.new(Weather.sources(input, opts, c), fn {name, w} ->
        {name, Decay.prepare(Map.put(c, :weather, w), w)}
      end)

    nominal = contexts["nominal"] || raise ArgumentError, "expected nominal weather"
    workers = Keyword.get(opts, :max_concurrency, min(4, System.schedulers_online()))
    u = Ensemble.prepare(Map.get(input, "uncertainty", %{}), contexts, workers)
    cases = Map.new(contexts, fn {name, ctx} -> {name, Flight.run(ctx, initial, c.b)} end)
    {row, last} = cases["nominal"]

    weather =
      Map.new(cases, fn {name, {r, _}} ->
        {name,
         Map.take(r, ~w(status reentry_epoch_s remaining_s))
         |> Map.put("weather", Weather.json(contexts[name].weather.identity))}
      end)

    heuristic =
      if t = row["remaining_s"] do
        %{
          "fraction" => u.fraction,
          "lower_epoch_s" => c.epoch + t * (1 - u.fraction),
          "upper_epoch_s" => c.epoch + t * (1 + u.fraction)
        }
      end

    sampled = Ensemble.run(u, contexts, initial, cases)

    %{
      "schema" => "reentry_prediction.v1",
      "model" => model(c),
      "input" => input,
      "nominal" => row,
      "weather_cases" => weather,
      "sampled" => sampled,
      "heuristic" => heuristic,
      "sensitivities" => Ensemble.sensitivities(u, nominal, initial, cases),
      "footprint" => Footprint.build(last, heuristic, sampled, c.eop)
    }
  end

  defp config(input, opts) do
    epoch = Arguments.number!(input["epoch_s"], "epoch_s", 536_500_800, 3_155_716_700)

    limit =
      Arguments.number!(Map.get(input, "horizon_years", 1), "horizon_years", 1.0e-8, 100) *
        Decay.year()

    if epoch + limit > 3_155_716_700,
      do: raise(ArgumentError, "horizon beyond analytic Sun coverage")

    interface = Arguments.number!(Map.get(input, "interface_km", 80), "interface_km", 60, 150)
    handoff = Arguments.positive!(Map.get(input, "handoff_loss_km", 1), "handoff_loss_km")

    ratio =
      Arguments.positive!(input["area_m2"], "area_m2") /
        Arguments.positive!(input["mass_kg"], "mass_kg")

    b =
      Arguments.number!(ratio, "area/mass", 1.0e-9, 0.05) *
        Arguments.number!(input["drag_coefficient"], "drag_coefficient", 0.1, 5)

    eop = Keyword.get(opts, :eop, Timeline.nominal())
    unless is_struct(eop, Timeline), do: raise(ArgumentError, "expected EOP timeline")

    %{
      epoch: epoch,
      limit: limit,
      interface: interface,
      handoff: handoff,
      b: b,
      floor: max(120, interface + 20),
      eop: eop,
      backend: Keyword.get(opts, :backend, if(Native.available?(), do: :native, else: :elixir)),
      step: 1,
      resolution: 1
    }
  end

  defp model(c) do
    %{
      "averaged" => Decay.settings(),
      "phase" => "mean_argument_of_latitude_j2",
      "gravity" => "j2",
      "integrator" => "dop853",
      "atmosphere" => "nrlmsise00",
      "backend" => Atom.to_string(c.backend),
      "handoff_loss_km" => c.handoff,
      "safety_perigee_km" => c.floor,
      "horizon_s" => c.limit,
      "interface_km" => c.interface,
      "ellipsoid" => "wgs84",
      "rotation" => Weather.json(Timeline.describe(c.eop))
    }
  end
end
