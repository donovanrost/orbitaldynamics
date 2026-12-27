defmodule Orbital.Attitude.Baseline.Scenarios do
  @moduledoc false
  alias Orbital.Attitude.{Law, Profile}
  alias Orbital.Attitude.Dynamics.Model
  alias Orbital.Foundation.{Epoch, Frame, Quaternion, StateVector, Vector3}

  @seed 7_301_927
  @frame Frame.earth_inertial_j2000()
  @axes [{1, 1, 1}, {1, -1, -1}, {-1, 1, -1}, {-1, -1, 1}]
  @inertia [[12, 0, 0], [0, 14, 0], [0, 0, 10]]
  def seed, do: @seed

  def fingerprint(result) do
    Map.delete(result, :timings_us)
    |> :erlang.term_to_binary([:deterministic])
    |> then(&:crypto.hash(:sha256, &1))
    |> Base.encode16(case: :lower)
  end

  defp wheels(opts) do
    for axis <- @axes, do: [axis: axis, max_torque_nm: 0.04, capacity_nms: 0.2] ++ opts
  end

  # Park-Miller recurrence with a distinct starting state for each scenario.
  def acquisition(index, seed \\ @seed) do
    {values, _} =
      Enum.map_reduce(1..10, seed + index, fn _, x ->
        next = rem(48_271 * x, 2_147_483_647)
        {2 * next / 2_147_483_647 - 1, next}
      end)

    [a, b, c, x, y, z | h] = values
    target = Quaternion.increment({120 * a, 120 * b, 120 * c})
    profile = Profile.new!(@frame, :utc, [Profile.hold(0, 300, target)])
    wheels = wheels(max_speed_rad_s: 400, torque_speed: [{0, 0.04}, {400, 0.02}])
    model = Model.new!(inertia_tensor_kg_m2: @inertia, wheels: wheels)

    initial = %{
      frame: @frame,
      epoch: Epoch.new!(0, :utc),
      quaternion: {1, 0, 0, 0},
      angular_velocity_deg_s: {x, y, z},
      wheel_momentum_nms: Enum.map(h, &(&1 * 0.1))
    }

    {model, initial, [duration_s: 300, diagnostics: false, tracking: [profile: profile]]}
  end

  def nadir(index, count, duration, diagnostics) do
    plates =
      for axis <- [{1, 0, 0}, {0, 1, 0}, {0, 0, 1}], sign <- [-1, 1] do
        %{
          area_m2: 1.0,
          normal_b: Vector3.scale(axis, sign),
          cop_b_m: Vector3.add(Vector3.scale(axis, sign * 0.5), {0.01, 0.02, 0.03}),
          cd: 2.2,
          rho_spec: 0.3,
          rho_diff: 0.2
        }
      end

    model =
      Model.new!(
        inertia_tensor_kg_m2: @inertia,
        gravity_gradient: true,
        drag: true,
        srp: true,
        plates: plates,
        wheels: wheels([])
      )

    source = fn times -> circular(times, index, count) end
    segment = Profile.law(0, duration, Law.nadir(:none, source: [orbit: :jerk]), :orbit)
    profile = Profile.new!(@frame, :utc, [segment])
    sources = %{orbit: source}
    {:ok, pose} = Profile.evaluate(profile, sources, 0)
    initial = Map.merge(pose, %{frame: @frame, epoch: Epoch.new!(0, :utc)})

    {model, initial,
     [
       duration_s: duration,
       diagnostics: diagnostics,
       orbit: source,
       tracking: [profile: profile, sources: sources]
     ]}
  end

  def circular(times, index, count) do
    n = :math.sqrt(398_600.4418 / 7000 ** 3)

    rows =
      for t <- times do
        a = t * n + 2 * :math.pi() * index / count
        c = :math.cos(a)
        s = :math.sin(a)
        r = {7000 * c, 7000 * s, 0}
        state = StateVector.new!(r, {-7000 * n * s, 7000 * n * c, 0}, Epoch.new!(t, :utc), @frame)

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
end
