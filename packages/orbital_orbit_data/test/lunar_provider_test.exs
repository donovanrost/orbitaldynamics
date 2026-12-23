defmodule Orbital.OrbitData.LunarProviderTest do
  use ExUnit.Case, async: true
  alias Orbital.Astro.{Trajectory.Provider, Environment.Ephemeris, Scenario, EarthOrientation}
  alias Orbital.Foundation.{Epoch, Frame, Vector3, CentralBody, StateVector, Spacecraft}

  @text """
  CCSDS_OEM_VERS = 3.0
  CREATION_DATE = 2026-01-01T00:00:00
  ORIGINATOR = analysis
  META_START
  OBJECT_NAME = Lunar
  OBJECT_ID = 2026-001A
  CENTER_NAME = MOON
  REF_FRAME = ICRF
  TIME_SYSTEM = UTC
  START_TIME = 2026-01-01T00:00:00
  STOP_TIME = 2026-01-01T00:01:00
  INTERPOLATION = HERMITE
  INTERPOLATION_DEGREE = 3
  META_STOP
  2026-01-01T00:00:00 1900 0 0 0 1.6 0
  2026-01-01T00:01:00 1900 96 0 0 1.6 0
  """

  setup do
    bytes = File.read!("../orbital_astro/test/fixtures/ephemeris/de440s-excerpt.bsp")
    {:ok, k} = Ephemeris.load({:binary, bytes})
    {:ok, e} = Orbital.Ccsds.Epoch.to_epoch("2026-01-01T00:00:00", "UTC")
    {:ok, p} = Ephemeris.prepare(k, :moon, :earth, {e, Epoch.add(e, 60)}, axes: :eci_j2000)
    %{ctx: %{epoch: e, duration: 60, step: 30}, p: p, bytes: Base.encode64(bytes), sha: k.sha256}
  end

  test "both inertial OEM frames are translated before row reconstruction", %{
    ctx: ctx,
    p: p,
    bytes: bytes,
    sha: sha
  } do
    for frame <- ["ICRF", "EME2000"] do
      spec = %{
        "kind" => "ephemeris",
        "origin" => "moon",
        "source" => String.replace(@text, "ICRF", frame),
        "spk_base64" => bytes
      }

      source = Provider.prepare!(spec, ctx)
      d = source.assumptions["trajectory_provider"]["parameters"]
      assert d["source_center"] == "moon" and d["translation_spk_sha256"] == sha

      for s <- Provider.states(source) do
        assert s.frame == Frame.earth_inertial_j2000()
        {r, v} = Ephemeris.at(p, s.epoch)

        rotate = fn x ->
          if frame == "ICRF",
            do: EarthOrientation.position(EarthOrientation.frame_bias(), x, :forward),
            else: x
        end

        dr = rotate.({1900, 1.6 * Epoch.diff(s.epoch, ctx.epoch), 0})
        dv = rotate.({0, 1.6, 0})
        assert Vector3.norm(Vector3.subtract(s.position_km, Vector3.add(r, dr))) < 1.0e-8
        assert Vector3.norm(Vector3.subtract(s.velocity_km_s, Vector3.add(v, dv))) < 1.0e-12
      end

      assert_raise Provider.Error, fn ->
        Provider.prepare!(Map.delete(spec, "spk_base64"), ctx)
      end

      assert_raise Provider.Error, fn ->
        Provider.prepare!(%{spec | "source" => String.replace(@text, "MOON", "EARTH")}, ctx)
      end
    end
  end

  test "Moon numerical source reuses the Earth/Sun kernel and rejects inconsistent physics", %{
    ctx: ctx,
    p: p,
    bytes: bytes,
    sha: sha
  } do
    state = StateVector.new!({1900, 0, 0}, {0, 1.6, 0}, ctx.epoch, Frame.moon_eme2000())

    scenario =
      Scenario.new!("orbit", Spacecraft.new!("orbiter", 100), state,
        central_body: CentralBody.moon(),
        duration_s: 60,
        output_step_s: 30
      )

    ctx = Map.put(ctx, :scenario, scenario)

    spec = %{
      "kind" => "numerical",
      "origin" => "moon",
      "gravity" => "point_mass",
      "third_body" => %{"spk_base64" => bytes}
    }

    source = Provider.prepare!(spec, ctx)
    d = source.assumptions["trajectory_provider"]["parameters"]
    assert d["source_frame"] == "moon_eme2000"
    assert d["translation_spk_sha256"] == sha and d["third_body"]["spk_sha256"] == sha
    {r, _} = Ephemeris.at(p, ctx.epoch)

    assert Vector3.norm(
             Vector3.subtract(source.first.position_km, Vector3.add(r, state.position_km))
           ) < 1.0e-8

    for change <- [
          %{"origin" => "earth"},
          %{"gravity" => "j2"},
          %{"drag" => %{"area_m2" => 1, "coefficient" => 2}}
        ] do
      assert_raise Provider.Error, fn -> Provider.prepare!(Map.merge(spec, change), ctx) end
    end
  end
end
