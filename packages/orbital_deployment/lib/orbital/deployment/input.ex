defmodule Orbital.Deployment.Input do
  @moduledoc false
  alias Orbital.Astro.{Constellation, Constellation.ShellOrbit, Environment.NRLMSISE00}
  alias Orbital.Foundation.{Arguments, Epoch}
  alias Orbital.Deployment.{Orbit, Weather}

  def prepare(input, opts) do
    opts = Keyword.validate!(opts, [:backend, :replay])

    backend =
      Keyword.get(opts, :backend, if(NRLMSISE00.Native.available?(), do: :native, else: :elixir))

    ensure(backend in [:native, :elixir], "invalid backend")
    mode = input["strategy"]
    ensure(mode in ["propulsive", "drag"], "invalid strategy")

    common =
      ~w(strategy design slots sun_direction epoch_s release craft deadlines_s objective drag j2 floor_km forecast actual_bands sample_s grace_s min_separation_km)

    specific =
      if mode == "drag",
        do: ~w(replan_epochs_s fraction phase_offset_deg refine_s),
        else: ~w(drift_altitudes_km node_tolerance_deg)

    allowed!(input, common ++ specific)
    ensure(is_boolean(Keyword.get(opts, :replay, true)), "invalid replay option")

    ensure(
      Keyword.get(opts, :replay, true) or Map.get(input, "min_separation_km", 0) == 0,
      "minimum separation requires replay"
    )

    ensure(backend != :native or NRLMSISE00.Native.available?(), "native MSIS is unavailable")
    drag = Map.get(input, "drag", true)
    j2 = Map.get(input, "j2", true)

    ensure(
      is_boolean(j2) and is_boolean(drag) and (mode != "drag" or drag),
      "invalid force options"
    )

    exp = Constellation.expand!(input["design"], input["sun_direction"], Orbit.year())
    slots = select(exp.slots, input["slots"])
    ensure(length(Enum.uniq_by(slots, & &1["class"])) == 1, "select one orbit class")
    orbit = elem(exp.orbits, hd(slots)["class"])
    calibrated = Orbit.model(orbit, j2)
    class = Enum.at(exp.evidence["classes"], hd(slots)["class"])
    radius = Orbit.radius() + class["altitude_km"]
    n = Orbit.kepler(radius)
    m = %{calibrated | a: radius, n: n, u: if(j2, do: calibrated.u, else: n)}
    ensure(m.i > 0.1 and m.i < 179.9, "non-equatorial class required")

    ensure(
      mode != "drag" or length(Enum.uniq_by(slots, & &1["raan_deg"])) == 1,
      "drag requires a single plane"
    )

    times = grid(input["deadlines_s"], 1, 365 * 86400)
    epoch = Epoch.new!(num(input["epoch_s"], -3.0e9, 3.0e9), :utc)
    release = input["release"]
    entries = input["craft"]

    ensure(
      is_list(entries) and length(entries) == length(slots),
      "one craft per selected slot required"
    )

    cartesian = is_map(release) and Map.has_key?(release, "position_km")

    fields =
      if cartesian,
        do: ~w(release_s rtn_m_s),
        else: ~w(phase_offset_deg altitude_offset_km node_offset_deg)

    equipment = if mode == "drag", do: ~w(high), else: ~w(isp_s capacity_m_s propellant_kg)
    Enum.each(entries, &allowed!(&1, ~w(id mass_kg low) ++ fields ++ equipment))
    {epoch, states} = states(release, entries, epoch, m, orbit)
    craft = Enum.zip_with(entries, states, &vehicle(&1, &2, mode))
    ensure(length(Enum.uniq_by(craft, & &1.id)) == length(craft), "duplicate craft id")

    grid =
      if mode == "propulsive",
        do: Enum.map(grid(input["drift_altitudes_km"], 150, 2000), &(&1 + Orbit.radius())),
        else: []

    objective = Map.get(input, "objective", if(mode == "drag", do: "time", else: "delta_v"))

    ensure(
      objective == "time" or (mode == "propulsive" and objective == "delta_v"),
      "invalid objective"
    )

    bands = Map.get(input, "actual_bands", [])
    ensure(is_list(bands), "actual_bands must be a list")
    forecast = Map.get(input, "forecast", "moderate")
    Enum.each([forecast | bands], &Weather.indices/1)

    replans =
      case Map.get(input, "replan_epochs_s", []) do
        [] -> []
        xs -> grid(xs, 1, List.last(times) - 1)
      end

    offset = if input["phase_offset_deg"] != nil, do: num(input["phase_offset_deg"], -360, 360)
    step = num(Map.get(input, "sample_s", 600), 1, 86400)
    ensure(List.last(times) / step <= 65000, "too many separation samples")

    %{
      m: m,
      slots: slots,
      craft: craft,
      epoch: epoch,
      mode: mode,
      grid: grid,
      times: times,
      refine: num(Map.get(input, "refine_s", 3600), 0, 365 * 86400),
      objective: objective,
      floor: Orbit.radius() + num(Map.get(input, "floor_km", 200), 150, 2000),
      node_tol: num(Map.get(input, "node_tolerance_deg", 0.2), 0, 180),
      forecast: forecast,
      bands: Enum.uniq([forecast | bands]),
      backend: backend,
      drag: drag,
      offset: offset,
      fraction: num(Map.get(input, "fraction", 0.5), 0, 1),
      replans: replans,
      sample: step,
      grace: num(Map.get(input, "grace_s", 0), 0, List.last(times)),
      separation: num(Map.get(input, "min_separation_km", 0), 0, 20000),
      replay: Keyword.get(opts, :replay, true),
      evidence: exp.evidence
    }
  end

  defp select(slots, nil), do: slots

  defp select(slots, ids) do
    ensure(is_list(ids), "expected slot triples")
    found = Enum.filter(slots, fn s -> [s["shell"], s["plane"], s["slot"]] in ids end)
    ensure(found != [] and length(found) == length(ids), "invalid slot subset")
    found
  end

  defp states(%{"position_km" => r, "velocity_km_s" => v} = release, entries, epoch, m, _) do
    allowed!(release, ~w(position_km velocity_km_s))

    nominal =
      Orbit.state(Arguments.vector!(r, "position"), Arguments.vector!(v, "velocity"), epoch)

    offsets = Enum.map(entries, &num(Map.get(&1, "release_s", 0), 0, 86400))
    last = Enum.max(offsets)

    states =
      Enum.zip_with(entries, offsets, fn e, t ->
        Orbit.separate(m, nominal, t, Map.get(e, "rtn_m_s", [0, 0, 0]), last)
      end)

    {Epoch.add(epoch, last), states}
  end

  defp states(release, entries, epoch, m, orbit) do
    allowed!(release, ~w(altitude_km phase_deg raan_deg))
    h = num(release["altitude_km"], 150, 2000)
    phase = num(release["phase_deg"], -360, 360)
    node = num(release["raan_deg"], -360, 360)

    {states, _} =
      Enum.map_reduce(entries, %{m.a => orbit}, fn e, cache ->
        a =
          Orbit.radius() + num(h + num(Map.get(e, "altitude_offset_km", 0), -100, 100), 150, 2000)

        u = phase + num(Map.get(e, "phase_offset_deg", 0), -360, 360)
        w = node + num(Map.get(e, "node_offset_deg", 0), -360, 360)
        key = a

        o =
          Map.get_lazy(cache, key, fn ->
            ShellOrbit.calibrate!(a - Orbit.radius(), m.i, Orbit.year())
          end)

        {%{a: a, u: u, w: w, state: Orbit.release(m, a, u, w, epoch, o)}, Map.put(cache, key, o)}
      end)

    {epoch, states}
  end

  defp vehicle(e, state, mode) do
    mass = num(e["mass_kg"], 0.001, 1.0e6)
    low = area(e["low"], mass)

    {high, isp, cap} =
      if mode == "drag" do
        high = area(e["high"], mass)
        ensure(high.b > low.b, "high mode must increase drag")
        {high, nil, 0.0}
      else
        isp = num(e["isp_s"], 1, 100_000)

        ensure(
          Map.has_key?(e, "propellant_kg") != Map.has_key?(e, "capacity_m_s"),
          "specify one propulsion limit"
        )

        cap =
          if e["propellant_kg"] do
            fuel = num(e["propellant_kg"], 0, mass)
            ensure(fuel < mass, "positive dry mass required")
            Orbital.Propulsion.g0() * isp * :math.log(mass / (mass - fuel))
          else
            num(e["capacity_m_s"], 0, 100_000)
          end

        {nil, isp, cap}
      end

    Map.merge(state, %{
      id: Arguments.id!(e["id"]),
      mass: mass,
      low: low,
      high: high,
      isp: isp,
      cap: cap
    })
  end

  defp area(e, mass) do
    allowed!(e, ~w(area_m2 drag_coefficient))
    area = num(e["area_m2"], 0.000001, 1.0e5)
    cd = num(e["drag_coefficient"], 0.001, 10)
    %{area: area, cd: cd, b: area * cd / mass}
  end

  defp grid([_ | _] = xs, lo, hi),
    do: xs |> Enum.map(&num(&1, lo, hi)) |> Enum.uniq() |> Enum.sort()

  defp grid(_, _, _), do: raise(ArgumentError, "expected nonempty grid")
  defp num(x, lo, hi), do: Arguments.number!(x, "deployment input", lo, hi)

  defp allowed!(map, keys),
    do:
      ensure(
        is_map(map) and Map.keys(map) -- keys == [],
        "unexpected deployment fields, expected a subset of #{inspect(keys)}"
      )

  defp ensure(false, message), do: raise(ArgumentError, message)
  defp ensure(true, _), do: :ok
end
