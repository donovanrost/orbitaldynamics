defmodule MissionReplay.Geometry do
  @moduledoc false
  alias Orbital.Astro.AccessGeometry
  alias Orbital.Astro.Propagators.Numerical.{Gravity, RK4}
  alias Orbital.Events.EventSearch.Source
  alias Orbital.Events.Events.Products

  alias Orbital.Foundation.{
    CentralBody,
    Epoch,
    Frame,
    Quaternion,
    StateVector,
    SurfaceSite,
    Trajectory,
    Vector3
  }

  alias Orbital.Attitude.{Alignment, Motion}
  alias Motion.{Agility, Allocation, Inertia, KeepOut}

  def prepare(p) do
    gravity = Gravity.zonal_j2(398_600.4418, 6378.137, 0.00108262668)
    rhs = fn t, r, v -> Gravity.acceleration(gravity, t, r, v, nil) end
    initial = {0.0, p.position_km, p.velocity_km_s}

    {states, _} =
      Enum.map_reduce(0..310, initial, fn i, {t, r, v} = state ->
        next =
          if i < 310 do
            {:ok, next, _} = RK4.advance(rhs, %{mode: :fixed_step, max_step_s: 10.0}, state, 60.0)
            next
          end

        {StateVector.new!(r, v, Epoch.new!(t, :tdb), Frame.earth_inertial_j2000()), next}
      end)

    tr = %Trajectory{scenario_id: :mission, states: states, assumptions: %{}}
    source = Source.from_trajectory!(tr, interpolation: :cubic_hermite)
    target = site("east", p.target_deg)
    station = site("west", p.station_deg)
    {:ok, targets} = Products.visibility(tr, target: target, earth_orientation: :synthetic)
    {:ok, stations} = Products.access(tr, ground_station: station, earth_orientation: :synthetic)

    %{
      targets: full(targets),
      stations: full(stations),
      target: look(source, target),
      station: look(source, station),
      limits: limits(p)
    }
  end

  defp full(events) do
    for e <- events,
        e.metadata.start_boundary == "refined_event",
        e.metadata.end_boundary == "refined_event",
        do: {Epoch.to_seconds(e.starts_at), Epoch.to_seconds(e.ends_at)}
  end

  defp site(id, {lat, lon, mask}), do: SurfaceSite.new!(id, lat, lon, minimum_elevation_deg: mask)

  defp look(source, site) do
    {_, origin} = constants = AccessGeometry.site(site, CentralBody.earth())

    fn t ->
      {:ok, state} = Source.at(source, t)
      {:ok, el} = AccessGeometry.elevation(state, constants, :synthetic)
      spin = Quaternion.increment({0, 0, 7.292115e-5 * t * 180 / :math.pi()})
      d = Vector3.subtract(Quaternion.rotate(spin, origin), state.position_km)
      r = Vector3.norm(d)
      %{los: Vector3.scale(d, 1 / r), range_km: r, elevation_deg: el}
    end
  end

  defp limits(p) do
    axes = [{1, 0, 0}, {0, 1, 0}, {0, 0, 1}]
    capacity = {0.2, 0.2, 0.2}

    model =
      Agility.new(%{
        axes: axes,
        capacity: capacity,
        motor: {0.1, 0.1, 0.1},
        initial: {0, 0, 0},
        inertia: Inertia.new!(Inertia.diagonal([2, 3, 4])),
        disturbance: {0, 0, 0},
        allocator: Allocation.prepare(axes, capacity, "pseudoinverse"),
        momentum_headroom_fraction: 0.1,
        torque_headroom_fraction: 0.2
      })

    caps = %{
      max_rate_deg_s: p.rate_deg_s,
      max_accel_deg_s2: p.accel_deg_s2,
      settling_s: p.settle_s,
      agility: model
    }

    if p.cone_deg > 0 do
      cone = %{
        id: "bright",
        axis: {1, 0, 0},
        reference: {-0.5, 0.8660254037844386, 0},
        low: p.cone_deg,
        high: 180
      }

      Map.put(caps, :keep_out, KeepOut.new!([cone]))
    else
      caps
    end
  end

  defp mount do
    h = :math.sqrt(0.5)
    {h, 0.0, -h, 0.0}
  end

  defp pose(los, t) do
    {:ok, q} = Alignment.from_direction(los, {0, 0, -1})

    %{
      "epoch_s" => t,
      "quaternion_wxyz" => Tuple.to_list(Quaternion.multiply(q, mount())),
      "angular_velocity_inertial_deg_s" => [0, 0, 0]
    }
  end

  def pointing(g, p, i) do
    {a, b} = Enum.fetch!(g.targets, i)
    mid = (a + b) / 2
    dt = elem(p.dwell_s, i)
    on = mid - dt / 2
    off = mid + dt / 2
    true = on >= a + 0.001 and off <= b - 0.001
    {rise, set} = Enum.find(g.stations, fn {t, _} -> t >= off end)
    collect = pose(g.target.(mid).los, on)
    down = pose(g.station.((rise + set) / 2).los, rise)
    {:ok, first} = Motion.transition(pose(p.reference_look, 0.0), collect, g.limits)
    momentum = List.to_tuple(first["wheel_timing"]["final_total_inertial_nms"])
    from = collect |> Map.put("epoch_s", off) |> Map.put(:momentum, momentum)
    {:ok, second} = Motion.transition(from, down, g.limits)
    q = Motion.at_epoch(first, on).quaternion

    fov =
      Enum.max(
        for k <- 0..100, do: Alignment.error_deg(q, {1, 0, 0}, g.target.(on + dt * k / 100).los)
      )

    body = Motion.at_epoch(second, rise).quaternion

    tx =
      for axis <- [{1, 0, 0}, {0, 1, 0}, {0, 0, 1}],
          do: Quaternion.rotate(body, Quaternion.rotate(Quaternion.inverse(mount()), axis))

    geometry = fn t ->
      true = t >= rise and t <= set
      sample = g.station.(t)
      z = Vector3.scale(sample.los, -1)
      x = {0, 0, 1}

      Map.merge(sample, %{
        spacecraft_axes: List.to_tuple(tx),
        ground_axes: {x, Vector3.cross(z, x), z}
      })
    end

    {%{
       target: {a, b},
       station: {rise, set},
       on: on,
       off: off,
       first: first,
       second: second,
       fov: fov,
       stop: min(set, rise + p.grant_s)
     }, geometry}
  end
end
