defmodule Orbital.Evidence.TrajectoryOemTest do
  use ExUnit.Case, async: true
  alias Orbital.Evidence.TrajectoryComparison

  @baseline Path.expand(
              "../../../priv/validation/external_truth/orekit_13_1_7_itrf_eop_mission_baseline",
              __DIR__
            )
  @oem Path.expand(
         "../../../../orbital_ccsds/test/fixtures/orekit/generated/physical.kvn",
         __DIR__
       )

  test "independent inertial OEM agrees at every physical baseline epoch" do
    samples =
      File.read!(Path.join(@baseline, "reference-output.json"))
      |> :json.decode()
      |> Map.fetch!("samples")

    {:ok, %{segments: [seg]}} = Orbital.Ccsds.Oem.decode(File.read!(@oem))
    origin = "2024-04-12T12:00:00"
    {:ok, series} = TrajectoryComparison.Oem.series(seg, origin)

    reference = %{
      coordinates: TrajectoryComparison.coordinates("EME2000", "UTC", origin),
      rows: Enum.map(samples, fn %{"eme2000" => [r, v], "elapsed_s" => t} -> {t * 1.0, r, v} end)
    }

    policy =
      TrajectoryComparison.policy("Printed ephemeris precision", %{
        "position_norm" => 1.0e-6,
        "velocity_norm" => 1.0e-9
      })

    assert {:ok, %{"status" => "pass"}} =
             TrajectoryComparison.compare("physical-oem", reference, series, %{}, policy)
  end

  test "packed seconds and original decimal labels retain civil time corrections" do
    for {origin, label, expected} <- [
          {"1961-01-01T00:00:00.000", "1961-01-01T00:00:01.000", 1.000000015},
          {"2016-366T23:59:59", "2017-001T00:00:00", 2.0},
          {"2016-366T23:59:60", "2016-366T23:59:60.000000000000000001", 1.0e-18}
        ] do
      metadata = %{
        "OBJECT_NAME" => "SAMPLE",
        "OBJECT_ID" => "1960-001A",
        "START_TIME" => origin,
        "STOP_TIME" => label,
        "TIME_SYSTEM" => "UTC",
        "REF_FRAME" => "EME2000",
        "CENTER_NAME" => "EARTH"
      }

      seg = Orbital.Ccsds.Oem.Segment.new!(metadata, [{label, 1, 2, 3, 4, 5, 6, 7, 8, 9}])
      assert {:ok, %{rows: [{^expected, _, _}]}} = TrajectoryComparison.Oem.series(seg, origin)
    end
  end
end
