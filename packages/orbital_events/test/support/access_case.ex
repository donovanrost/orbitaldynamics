defmodule Orbital.Events.AccessCase do
  @moduledoc false
  alias Orbital.Astro.{AccessGeometry, EarthOrientation.Series, EarthOrientation.Timeline}
  alias Orbital.Events.Events.Products
  alias Orbital.Events.EventDetectors.{AccessWindows, TargetVisibility}
  alias Orbital.Foundation.{Epoch, Frame, StateVector, SurfaceSite, Trajectory}

  def series(opts \\ []) do
    path =
      Path.expand(
        "../../../orbital_astro/test/fixtures/earth_orientation/prediction.txt",
        __DIR__
      )

    {:ok, s} = Series.parse(File.read!(path), opts)
    s
  end

  def arc(scale, source, count \\ 201, inclination_deg \\ 0.0) do
    start = if source == :synthetic, do: 0, else: ((61368 - 51544.5) * 86400) |> trunc()

    inc = inclination_deg * :math.pi() / 180

    states =
      for i <- 0..(count - 1) do
        a = i * 60 * 0.0011
        c = :math.cos(a)
        s = :math.sin(a)

        StateVector.new!(
          {7000 * c, 7000 * s * :math.cos(inc), 7000 * s * :math.sin(inc)},
          {-7.7 * s, 7.7 * c * :math.cos(inc), 7.7 * c * :math.sin(inc)},
          Epoch.new!(start + 60 * i, 123_456_789_123_456, scale),
          Frame.earth_inertial_j2000()
        )
      end

    {:ok, tl} = Timeline.for_states(source, states)
    {%Trajectory{scenario_id: :arc, states: states, assumptions: %{}}, tl}
  end

  def reference(%Timeline{} = tl), do: %{tl | packed: nil}

  def reference(:synthetic) do
    %AccessGeometry.Samples{
      orientation: %AccessGeometry.Samples{orientation: :synthetic, positions: %{}},
      positions: %{}
    }
  end

  def site(lon), do: SurfaceSite.new!("site", 0, lon, minimum_elevation_deg: 5.0)

  def outputs(tr, tl, primary \\ site(30)) do
    station = [ground_station: primary, earth_orientation: tl]
    target = [target: primary, earth_orientation: tl]

    [
      Products.access(tr, station),
      Products.visibility(tr, target),
      Products.access_many(tr, [primary, site(-60), primary], earth_orientation: tl),
      AccessWindows.detect(tr, station),
      TargetVisibility.detect(tr, target),
      AccessWindows.detect(tr, [{:boundary_refinement, :bracketed_bisection} | station]),
      AccessWindows.detect(tr, [{:boundary_refinement, :linear_sample_crossing} | station]),
      TargetVisibility.detect(tr, [{:boundary_refinement, :linear_sample_crossing} | target])
    ]
  end

  # Propagate independently with the public ground RK4 and degree-two model.
  def mission do
    alias Orbital.Astro.Propagators.Numerical.{Gravity, RK4}
    gravity = Gravity.zonal_j2(398_600.4418, 6378.137, 0.00108262668)
    rhs = fn t, r, v -> Gravity.acceleration(gravity, t, r, v, nil) end
    step = %{mode: :fixed_step, max_step_s: 10.0}
    initial = {0.0, {7000.0, 0.0, 0.0}, {0.0, 7.55, 0.0}}

    {states, _} =
      Enum.map_reduce(0..1440, initial, fn _, {t, r, v} = state ->
        {:ok, next, _} = RK4.advance(rhs, step, state, 60.0)
        {StateVector.new!(r, v, Epoch.new!(t, :tdb), Frame.earth_inertial_j2000()), next}
      end)

    tr = %Trajectory{scenario_id: :mission, states: states, assumptions: %{}}
    target = SurfaceSite.new!("target-east", 0, 30, minimum_elevation_deg: 10)
    station = SurfaceSite.new!("station-west", 0, -60, minimum_elevation_deg: 5)

    for {:ok, events} <- [
          Products.visibility(tr, target: target, earth_orientation: :synthetic),
          Products.access(tr, ground_station: station, earth_orientation: :synthetic)
        ] do
      for e <- events,
          do:
            {Float.round(Epoch.to_seconds(e.starts_at), 6),
             Float.round(Epoch.to_seconds(e.ends_at), 6)}
    end
  end

  def identity(tr, tl) do
    path = :filename.join(:code.priv_dir(:orbital_events), ~c"access.so")

    {Orbital.Events.Access.Native.module_info(:md5), :crypto.hash(:sha256, File.read!(path)),
     :crypto.hash(:sha256, :erlang.term_to_binary(outputs(tr, tl), [:deterministic]))}
  end

  def hold(tr, opts) do
    result = Products.access(tr, opts)
    Process.register(self(), :access_ready)

    receive do
      :publish -> result
    after
      10000 -> raise "publication timed out"
    end
  end
end
