defmodule Orbital.Evidence.GmatMissionBaselineTest do
  use ExUnit.Case, async: true

  alias Orbital.Evidence.ExternalTruth.{
    GmatGravity,
    GmatMissionBaseline,
    MissionBaseline,
    StrictBundle
  }

  alias Orbital.Foundation.Epoch
  alias Orbital.Evidence.Truth

  @id "truth.gmat.mission_baseline"

  test "the matched arc closes the large raw disagreement on all 25 epochs" do
    assert {:ok, report, swaps} = GmatMissionBaseline.verify()
    assert {:ok, _} = Orbital.Artifact.Catalog.validate(report)
    assert report["dataset"] == Truth.reference(@id)
    assert report["schema_version"] == 2
    assert report["status"] == "pass"
    cases = Map.new(report["cases"], &{&1["id"], &1})
    assert map_size(cases) == 8
    for {_, c} <- cases, {_, summary} <- c["quantities"], do: assert(summary["count"] == 25)
    assert cases["raw_inertial"]["quantities"]["position_norm"]["max"] > 65
    assert cases["propagation"]["quantities"]["in_track"]["max"] < 6.0e-7
    assert cases["closure_inertial"]["quantities"]["position_norm"]["max"] < 8.0e-7
    assert cases["closure_fixed"]["quantities"]["position_norm"]["max"] < 0.0009
    assert length(swaps.sidereal) == 25
    assert Enum.all?(swaps.sidereal, &(&1.remainder_m < 2.0e-8))
    assert_in_delta Enum.max(Enum.map(swaps.sidereal, &abs(&1.offset_us))), 0.71442, 0.001
    assert_in_delta hd(swaps.pole), 65.7464, 0.0001
    assert_in_delta hd(swaps.bias), 0.783, 0.001
    assert_in_delta hd(swaps.interpolation), 0.01482, 0.00001
    assert_in_delta hd(swaps.reduction), 1.514, 0.001
  end

  test "linear interpolation stays within the UTC date even away from noon" do
    b = Truth.load!(@id)
    {:ok, series} = MissionBaseline.orientation(%{source_bytes: b.members})
    epoch = MissionBaseline.initial_epoch("2024-04-12T23:00:00")
    assert {:error, :unsupported_gmat_day} = GmatGravity.interval(series, epoch, 3600)
    assert {:ok, interval} = GmatGravity.interval(series, epoch, 3599)
    assert {:ok, p} = GmatGravity.parameters(interval, Epoch.add(epoch, -23 * 3600))
    assert_in_delta p.supplied.xp_arcsec, -0.007461, 1.0e-12
    assert {:error, :outside_gmat_day} = GmatGravity.parameters(interval, Epoch.add(epoch, 3600))

    assert {:error, :outside_gmat_day} =
             GmatGravity.parameters(interval, Epoch.add(epoch, -23 * 3600 - 1))
  end

  @tag :tmp_dir
  test "rejects a changed script before replay", %{tmp_dir: tmp} do
    File.cp_r!(Truth.path(@id), tmp)
    File.write!(Path.join(tmp, "mission.script"), "% edit", [:append])
    assert {:error, reason} = GmatMissionBaseline.verify(bundle_path: tmp)
    assert inspect(reason) =~ "mission.script"
  end

  test "raw TAI dates must resolve the grid and every field must parse" do
    b = Truth.load!(@id)
    {:ok, c} = StrictBundle.parse_properties_strict(b.members["case.properties"])
    bytes = b.members["states.txt"]
    [stamp, x, rest] = String.split(bytes, " ", parts: 3)
    assert {:ok, rows} = GmatMissionBaseline.parse(bytes, c)
    assert Enum.max_by(rows, &abs(&1.drift)).drift |> abs() < 7.0e-7

    assert {:error, {:epoch_drift, 0}} =
             GmatMissionBaseline.parse("30413.00043 " <> x <> " " <> rest, c)

    assert {:error, {:invalid_report_row, 0}} =
             GmatMissionBaseline.parse(stamp <> " NaN " <> rest, c)

    assert {:error, :invalid_report_length} = GmatMissionBaseline.parse(bytes <> "\n", c)
  end
end
