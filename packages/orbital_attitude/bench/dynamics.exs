# Run with MIX_ENV=prod mix run bench/dynamics.exs moving 64
alias Orbital.Attitude.{Dynamics, Law, Profile}
alias Orbital.Attitude.Dynamics.Model
alias Orbital.Foundation.{Epoch, Frame, StateVector, Vector3}

[mode, count] = System.argv()
count = String.to_integer(count)
frame = Frame.earth_inertial_j2000()
n = :math.sqrt(398_600.4418 / 7000 ** 3)
axes = [{1, 0, 0}, {0, 1, 0}, {0, 0, 1}]

plates =
  for axis <- axes,
      sign <- [-1, 1],
      do: %{
        area_m2: 1.0,
        normal_b: Vector3.scale(axis, sign),
        cop_b_m: Vector3.add(Vector3.scale(axis, sign * 0.5), {0.01, 0.02, 0.03}),
        cd: 2.2,
        rho_spec: 0.3,
        rho_diff: 0.2
      }

wheels =
  for axis <- [{1, 1, 1}, {1, -1, -1}, {-1, 1, -1}, {-1, -1, 1}],
      do: [axis: axis, max_torque_nm: 0.04, capacity_nms: 0.2]

model =
  Model.new!(
    inertia_tensor_kg_m2: [[12, 0, 0], [0, 14, 0], [0, 0, 10]],
    gravity_gradient: true,
    drag: true,
    srp: true,
    plates: plates,
    wheels: wheels
  )

job = fn k ->
  source = fn times ->
    rows =
      for t <- times do
        a = t * n + 2 * :math.pi() * k / count
        c = :math.cos(a)
        s = :math.sin(a)
        r = {7000 * c, 7000 * s, 0}
        state = StateVector.new!(r, {-7000 * n * s, 7000 * n * c, 0}, Epoch.new!(t, :utc), frame)

        %{
          state: state,
          acceleration: Vector3.scale(r, -n * n),
          jerk: Vector3.scale(state.velocity_km_s, -n * n),
          sun_position_km: {149_597_870.7, 0, 0},
          density_kg_m3: 1.0e-13
        }
      end

    {:ok, rows}
  end

  segment =
    case mode do
      "moving" -> Profile.law(0, 86400, Law.nadir(:none, source: [orbit: :jerk]), :orbit)
      "hold" -> Profile.hold(0, 86400, {1, 0, 0, 0})
    end

  p = Profile.new!(frame, :utc, [segment])
  sources = %{orbit: source}
  {:ok, pose} = Profile.evaluate(p, sources, 0)
  i = Map.merge(pose, %{frame: frame, epoch: Epoch.new!(0, :utc)})
  {model, i, [duration_s: 86400, orbit: source, tracking: [profile: p, sources: sources]]}
end

run = fn ->
  {us, results} =
    :timer.tc(fn ->
      0..(count - 1)
      |> Stream.map(job)
      |> Dynamics.propagate_many()
      |> Enum.map(fn {:ok, r} -> r end)
    end)

  totals =
    Enum.reduce(results, %{}, fn r, acc ->
      Map.merge(acc, r.timings_us, fn _, x, y -> x + y end)
    end)

  IO.inspect(totals, label: "fleet stage totals (us)")

  if path = System.get_env("TRACKING_RESULTS") do
    rows =
      for r <- results,
          do: {r.summary.max_error_deg, r.final_state.wheel_momentum_nms, r.summary.integrator}

    File.write!(path, :erlang.term_to_binary(rows))
  end

  IO.inspect(
    {mode, count, us, hd(results).timings_us, hd(results).summary.integrator,
     hd(results).summary.max_error_deg,
     Enum.sum(for r <- results, do: byte_size(hd(r.profile.segments).spans))}
  )
end

for _ <- 1..if(count == 1, do: 4, else: 1), do: run.()
