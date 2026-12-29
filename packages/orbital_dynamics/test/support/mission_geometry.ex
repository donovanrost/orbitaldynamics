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
    gravity = Gravity.zonal_j2(p.mu_km3_s2, p.radius_km, p.j2)
    rhs = fn t, r, v -> Gravity.acceleration(gravity, t, r, v, nil) end
    initial = {0.0, p.position_km, p.velocity_km_s}

    count = trunc(p.horizon_s / p.anchor_s)
    true = count * p.anchor_s == p.horizon_s

    true =
      elem(p.target_deg, 0) == 0 and elem(p.station_deg, 0) == 0 and elem(p.position_km, 2) == 0 and
        elem(p.velocity_km_s, 2) == 0

    # The public synthetic orientation and reference ellipsoid have fixed parameters.
    shape = CentralBody.surface(CentralBody.earth())
    true = shape.a_km == p.radius_km and shape.f == 1 / p.inverse_flattening
    true = AccessGeometry.synthetic_rate_rad_s() == p.spin_rad_s

    {states, _} =
      Enum.map_reduce(0..count, initial, fn i, {t, r, v} = state ->
        next =
          if i < count do
            {:ok, next, _} =
              RK4.advance(rhs, %{mode: :fixed_step, max_step_s: p.rk4_s}, state, p.anchor_s)

            next
          end

        {StateVector.new!(r, v, Epoch.new!(t, :tdb), Frame.earth_inertial_j2000()), next}
      end)

    tr = %Trajectory{scenario_id: :mission, states: states, assumptions: %{}}
    source = Source.from_trajectory!(tr, interpolation: :cubic_hermite)
    target = site("east", p.target_deg)
    station = site("west", p.station_deg)
    opts = [earth_orientation: :synthetic, root_tolerance_s: p.root_s]
    controls = Products.controls(source, tr, opts)
    true = controls[:max_check_step_s] == p.scan_s and controls[:time_tolerance_s] == p.root_s
    {:ok, targets} = Products.visibility(tr, [target: target] ++ opts)
    {:ok, stations} = Products.access(tr, [ground_station: station] ++ opts)

    %{
      targets: full(targets),
      stations: full(stations),
      target: look(p, source, target),
      station: look(p, source, station),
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

  defp look(p, source, site) do
    {_, origin} = constants = AccessGeometry.site(site, CentralBody.earth())

    fn t ->
      {:ok, state} = Source.at(source, t)
      {:ok, el} = AccessGeometry.elevation(state, constants, :synthetic)
      spin = Quaternion.increment({0, 0, p.spin_rad_s * t * 180 / :math.pi()})
      d = Vector3.subtract(Quaternion.rotate(spin, origin), state.position_km)
      r = Vector3.norm(d)
      %{los: Vector3.scale(d, 1 / r), range_km: r, elevation_deg: el}
    end
  end

  defp limits(p) do
    axes = [{1, 0, 0}, {0, 1, 0}, {0, 0, 1}]
    capacity = Tuple.duplicate(p.wheel_nms, 3)

    model =
      Agility.new(%{
        axes: axes,
        capacity: capacity,
        motor: Tuple.duplicate(p.motor_nm, 3),
        initial: {0, 0, 0},
        inertia: Inertia.new!(Inertia.diagonal(Tuple.to_list(p.inertia_kg_m2))),
        disturbance: {0, 0, 0},
        allocator: Allocation.prepare(axes, capacity, "pseudoinverse"),
        momentum_headroom_fraction: p.momentum_headroom,
        torque_headroom_fraction: p.torque_headroom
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
        axis: p.cone_axis,
        reference: p.bright,
        low: p.cone_deg,
        high: 180
      }

      Map.put(caps, :keep_out, KeepOut.new!([cone]))
    else
      caps
    end
  end

  defp pose(p, los, t) do
    {:ok, q} = Alignment.from_direction(los, p.roll)

    %{
      "epoch_s" => t,
      "quaternion_wxyz" => Tuple.to_list(Quaternion.multiply(q, p.mount_wxyz)),
      "angular_velocity_inertial_deg_s" => [0, 0, 0]
    }
  end

  def pointing(g, p, i) do
    with {a, b} <- Enum.at(g.targets, i),
         mid = (a + b) / 2,
         dt = elem(p.dwell_s, i),
         on = mid - dt / 2,
         off = mid + dt / 2,
         true <- on >= a + p.guard_s and off <= b - p.guard_s do
      case Enum.find(g.stations, fn {t, _} -> t >= off end) do
        nil -> {:refused, "downlink", %{"reason" => "no_contact"}}
        station -> transitions(g, p, {a, b}, station, on, off, mid)
      end
    else
      _ -> {:refused, "collection", %{"reason" => "window"}}
    end
  end

  defp leg(name, from, to, limits) do
    case Motion.transition(from, to, limits) do
      {:ok, plan} -> {:ok, plan}
      {_, evidence} -> {:refused, name, evidence}
    end
  end

  defp transitions(g, p, target, {rise, set} = station, on, off, mid) do
    collect = pose(p, g.target.(mid).los, on)
    down = pose(p, g.station.((rise + set) / 2).los, rise)

    with {:ok, first} <- leg("collection", pose(p, p.reference_look, 0.0), collect, g.limits),
         momentum = List.to_tuple(first["wheel_timing"]["final_total_inertial_nms"]),
         from = collect |> Map.put("epoch_s", off) |> Map.put(:momentum, momentum),
         {:ok, second} <- leg("downlink", from, down, g.limits) do
      axis = Alignment.boresight(p.mount_wxyz)

      errors =
        for k <- 0..100 do
          t = on + (off - on) * k / 100
          Alignment.error_deg(Motion.at_epoch(first, t).quaternion, axis, g.target.(t).los)
        end

      mount = Quaternion.inverse(p.mount_wxyz)
      axes = for axis <- [{1, 0, 0}, {0, 1, 0}, {0, 0, 1}], do: Quaternion.rotate(mount, axis)
      terminal = Motion.at_epoch(second, rise).quaternion

      geometry = fn t ->
        true = t >= rise and t <= set
        %{quaternion: ^terminal, angular_velocity_deg_s: rate} = Motion.at_epoch(second, t)
        true = Vector3.norm(rate) == 0
        tx = Enum.map(axes, &Quaternion.rotate(terminal, &1))
        sample = g.station.(t)
        z = Vector3.scale(sample.los, -1)
        x = {0, 0, 1}

        Map.merge(sample, %{
          spacecraft_axes: List.to_tuple(tx),
          ground_axes: {x, Vector3.cross(z, x), z}
        })
      end

      {%{
         target: target,
         station: station,
         on: on,
         off: off,
         first: first,
         second: second,
         fov: Enum.max(errors),
         stop: min(set, rise + p.grant_s)
       }, geometry}
    end
  end
end
