defmodule Orbital.Lifetime do
  @moduledoc """
  Orbit-averaged Earth LEO decay and post-mission disposal screening.
  See the package guide for inputs, uncertainty and validity limits.
  """
  alias Orbital.Lifetime.{Decay, Orbit, Forecast, Disposal}
  alias Orbital.Foundation.{Arguments, Epoch}
  alias Orbital.Astro.Environment.NRLMSISE00.Native
  alias Orbital.Astro.ReferenceData.MsisWeather

  @doc "Run solar scenarios to reentry or horizon_years (default 100)."
  def predict!(input, opts \\ []) do
    years = Map.get(input, "horizon_years", 100)
    {report, _, _} = run(input, opts, years, "orbit_lifetime.v1", ["horizon_years"])
    report
  end

  @doc "Screen the governing case or all cases against a time limit from the input epoch."
  def disposal!(input, opts \\ []) do
    years =
      case input["max_years"] do
        "5_year" -> 5
        "25_year" -> 25
        n -> n
      end

    {report, c, contexts} =
      run(input, opts, years, "disposal_assessment.v1", ["max_years", "governing"])

    Disposal.assess(report, c, contexts, Map.get(input, "governing", "nominal"))
  end

  defp run(input, opts, years, version, keys) do
    allowed = ~w(epoch_s orbit mass_kg area_m2 drag_coefficient reentry_km cases) ++ keys
    unless Map.keys(input) -- allowed == [], do: raise(ArgumentError, "unexpected lifetime input")
    opts = Keyword.validate!(opts, [:backend, :forecast, :weather])
    backend = Keyword.get(opts, :backend, if(Native.available?(), do: :native, else: :elixir))
    epoch = Arguments.number!(input["epoch_s"], "epoch_s", 536_500_800, 3_155_716_700)
    floor = Arguments.number!(Map.get(input, "reentry_km", 120), "reentry_km", 120, 250)
    limit = Arguments.number!(years, "years", 1.0e-8, 100) * Decay.year()
    mass = Arguments.positive!(input["mass_kg"], "mass_kg")
    area = Arguments.positive!(input["area_m2"], "area_m2")
    cd = Arguments.number!(input["drag_coefficient"], "drag_coefficient", 0.1, 5)

    unless area / mass >= 1.0e-9 and area / mass <= 0.05,
      do: raise(ArgumentError, "area/mass must be within 1e-9 to 0.05 m²/kg")

    s = Orbit.initial(input["orbit"], Epoch.new!(epoch, :utc))

    unless Orbit.perigee(s) > floor and Orbit.apogee(s) <= 2000.00000001 and
             s.i * 180 / :math.pi() >= 0.1 and s.i * 180 / :math.pi() <= 179.9,
           do: raise(ArgumentError, "orbit outside lifetime domain")

    c = %{
      epoch: epoch,
      floor: floor,
      limit: limit,
      mass: mass,
      b: cd * area / mass,
      area: area,
      cd: cd,
      s: s,
      backend: backend,
      step: 1,
      resolution: 1
    }

    sources = sources(input, opts, c)

    if version == "disposal_assessment.v1" do
      governing = Map.get(input, "governing", "nominal")

      unless governing == "all" or Map.has_key?(sources, governing),
        do: raise(ArgumentError, "unknown governing case")
    end

    contexts = Map.new(sources, fn {name, w} -> {name, Decay.prepare(c, w)} end)

    rows =
      Map.new(contexts, fn {name, ctx} ->
        result = Decay.run(ctx, s, c.b)
        {name, row(result, c, sources[name])}
      end)

    model =
      Map.merge(Decay.settings(), %{
        "backend" => Atom.to_string(backend),
        "atmosphere" => "nrlmsise00",
        "gravity" => "secular_j2",
        "reentry_km" => floor
      })

    {%{
       "schema" => version,
       "model" => model,
       "input" => input,
       "horizon_s" => limit,
       "cases" => rows
     }, c, contexts}
  end

  defp sources(input, opts, c) do
    cases =
      cond do
        opts[:weather] && (Map.has_key?(input, "cases") or opts[:forecast] != nil) ->
          raise ArgumentError, "conflicting weather sources"

        opts[:weather] ->
          opts[:weather]

        Map.has_key?(input, "cases") ->
          if opts[:forecast], do: raise(ArgumentError, "conflicting forecast")

          unless is_map(input["cases"]), do: raise(ArgumentError, "cases must be a map")

          Map.new(input["cases"], fn
            {name, rows} when is_list(rows) -> {name, MsisWeather.profile!(rows)}
            {name, band} -> {name, MsisWeather.band!(band)}
          end)

        true ->
          forecast = opts[:forecast] || Forecast.shipped()

          Map.new(~w(low nominal high), fn name ->
            {name, Forecast.weather!(forecast, name, c.epoch + c.limit)}
          end)
      end

    unless is_map(cases) and map_size(cases) > 0 and
             Enum.all?(cases, fn {name, w} ->
               is_binary(name) and String.valid?(name) and name not in ["", "all"] and
                 is_struct(w, MsisWeather)
             end),
           do: raise(ArgumentError, "expected named weather cases")

    cases
  end

  defp row(r, c, w) do
    %{
      "status" => if(r.hit, do: "reentered", else: "censored"),
      "lifetime_s" => if(r.hit, do: r.t),
      "lower_bound_s" => unless(r.hit, do: r.t),
      "reentry_epoch_s" => if(r.hit, do: c.epoch + r.t),
      "first_breakdown" => r.flag,
      "terminal_estimate" => r.flag != nil,
      "samples" => r.samples,
      "steps" => r.steps,
      "density_evaluations" => r.calls,
      "weather" => json(w.identity)
    }
  end

  defp json(v) when is_map(v), do: Map.new(v, fn {k, x} -> {to_string(k), json(x)} end)
  defp json(v) when is_list(v), do: Enum.map(v, &json/1)
  defp json(v) when is_atom(v) and v not in [true, false, nil], do: Atom.to_string(v)
  defp json(v), do: v
end
