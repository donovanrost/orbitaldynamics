defmodule Orbital.Reflector.Path.ReflectedBeamHoldTest do
  use ExUnit.Case, async: false
  @moduletag :integration
  alias Orbital.Astro.{Propagators.J2, SphericalScene}
  alias Orbital.Astro.Environment.{CachedEnvironment, SourceBoundProvider}
  alias Orbital.Foundation.{Arguments, CentralBody, Epoch, Frame, Pointing, StateVector}
  alias Orbital.MissionAnalysis.Path.Checks.Angular
  alias Orbital.MissionAnalysis.Native
  alias Orbital.Reflector.Path.Checks.ReflectedBeam
  @t 820_500_000.0

  setup_all do
    unless Native.available?() do
      {_, 0} =
        System.cmd(Path.expand("../orbital_mission_analysis/native/platform/build"), [],
          stderr_to_stdout: true
        )

      Native.load!(
        "../orbital_mission_analysis/native/platform/target/release/liborbital_platform"
      )
    end

    {:ok, data} = SourceBoundProvider.load(SourceBoundProvider.checked_in_options())

    scene =
      SphericalScene.new!(
        CentralBody.earth(),
        Frame.earth_inertial_j2000(),
        :utc,
        {CachedEnvironment, data}
      )

    %{scene: scene, point: Pointing.new!(scene.frame, {1, 0, 0, 0})}
  end

  test "one-step positions match J2 exactly and both limb margins respect the replay band", %{
    scene: scene,
    point: point
  } do
    :rand.seed(:exsss, {17, 117, 29})

    errors =
      for i <- 0..99 do
        axis =
          case i do
            0 -> {-1.0, 1.0e-14, 0.0}
            1 -> {1.0, 1.0e-14, 0.0}
            _ -> Arguments.unit!(List.to_tuple(for _ <- 1..3, do: :rand.uniform() - 0.5), "axis")
          end

        x = 6400 + 36000 * :rand.uniform()
        y = if i < 2, do: 0.0, else: 7000 * :rand.uniform()
        z = if i < 2, do: 0.0, else: -5000 * :rand.uniform()
        state = StateVector.new!({x, y, z}, {0.0, 6.75, -3.64}, Epoch.new!(@t, :utc), scene.frame)
        rule = %{kind: "body_limb", scene: scene, axis: axis, low: -10.0, high: 120.0}
        params = Native.parameters(scene.body, axis, rule.low, rule.high)
        step = :rand.uniform() * 0.25
        {first, rows} = Native.diagnostics(pack(state), params, @t, step, 120, 1)
        assert {^first, _} = Native.check(pack(state), params, @t, step, 120, 1, {0, 0})

        for stride <- [2, 4, 5, 20], offset <- [0, stride - 1] do
          expected =
            Enum.find(0..119, 120, fn i ->
              rem(i, stride) != offset and :binary.at(rows, i * 42) != 0
            end)

          assert {^expected, _} =
                   Native.check(pack(state), params, @t, step, 120, 1, {offset, stride})
        end

        for {<<status, 1, x::float-native, y::float-native, z::float-native, lo::float-native,
               hi::float-native>>, n} <-
              Enum.with_index(for <<row::binary-size(42) <- rows>>, do: row) do
          {:ok, s} = J2.coast(state, scene.body, @t + n * step - @t, 30)
          assert {x, y, z} === s.position_km
          {:ok, %{checks: [lower, upper]}} = Angular.evaluate(s, point, %{}, rule)
          if status != 2, do: assert(status == 0 == (lower.margin >= 0 and upper.margin >= 0))
          max(abs(lo - lower.margin), abs(hi - upper.margin))
        end
        |> Enum.max()
      end

    assert Enum.max(errors) * 1000 <= 1.0e-10
  end

  test "grazing sight lines straddle both inclusive angular limits", %{scene: scene, point: point} do
    radius = scene.body.equatorial_radius_km

    errors =
      for x <- [radius + 2.0e-8, 7000.0, 42000.0],
          sign <- [-1, 1],
          delta <- [-1.0e-8, -1.0e-11, 0.0, 1.0e-11, 1.0e-8],
          side <- [:low, :high] do
        state =
          StateVector.new!({x, 0.0, 0.0}, {0.0, 7.0, 0.0}, Epoch.new!(@t, :utc), scene.frame)

        angle = :math.asin(radius / x) + delta * :math.pi() / 180
        axis = {-:math.cos(angle), sign * :math.sin(angle), 0.0}
        {low, high} = if side == :low, do: {0.0, 180.0}, else: {-180.0, 0.0}
        rule = %{kind: "body_limb", scene: scene, axis: axis, low: low, high: high}
        params = Native.parameters(scene.body, axis, low, high)

        {_,
         <<status, 0, ^x::float-native, +0.0::float-native, +0.0::float-native, lo::float-native,
           hi::float-native>>} =
          Native.diagnostics(pack(state), params, @t, 1.0, 1, 0)

        {:ok, %{checks: [lower, upper]}} = Angular.evaluate(state, point, %{}, rule)

        if abs(delta) < 1.0e-10 do
          assert status == 2
        else
          assert status == if(lower.margin >= 0 and upper.margin >= 0, do: 0, else: 1)
        end

        max(abs(lo - lower.margin), abs(hi - upper.margin))
      end

    assert Enum.max(errors) * 1000 <= 1.0e-10
  end

  test "near thresholds and inside states require scalar replay, unknown optics cannot pass", %{
    scene: scene,
    point: point
  } do
    radius = scene.body.equatorial_radius_km
    axis = {0.0, 1.0, 0.0}

    for x <- [radius - 1, radius, radius + 1.0e-9, 7000.0] do
      s = StateVector.new!({x, 0.0, 0.0}, {0.0, 7.0, 0.0}, Epoch.new!(@t, :utc), scene.frame)
      limit = 90.0 - SphericalScene.degrees(:math.asin(min(1.0, radius / x)))

      for delta <- [-1.0e-11, 0.0, 1.0e-11] do
        params = Native.parameters(scene.body, axis, limit + delta, 180)
        assert {0, <<2, 1, _::binary>>} = Native.diagnostics(pack(s), params, @t, 1.0, 1, 1)
      end

      if x == 7000.0 do
        params = Native.parameters(scene.body, axis, -180, 180)

        for {behavior, code, status} <- [
              {"blocked_by_assumption", 1, :supported},
              {"unknown", 2, :unknown}
            ] do
          mode = %{"parameters" => %{"optical_behavior" => behavior}}

          assert {:ok, %{checks: [%{status: ^status}]}} =
                   ReflectedBeam.evaluate(s, point, mode, %{})

          {first, <<0, ^code, _::binary>>} = Native.diagnostics(pack(s), params, @t, 1.0, 1, code)
          assert first == if(status == :supported, do: 1, else: 0)
        end

        assert_raise ArgumentError, fn -> Native.diagnostics(pack(s), params, @t, 1.0, 513, 1) end
        assert_raise ArgumentError, fn -> Native.diagnostics(<<>>, params, @t, 1.0, 1, 1) end
      end
    end
  end

  defp pack(s) do
    for v <- [@t | Tuple.to_list(s.position_km) ++ Tuple.to_list(s.velocity_km_s)],
        into: <<>>,
        do: <<v::float-native>>
  end
end
