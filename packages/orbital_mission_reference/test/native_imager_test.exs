defmodule Orbital.MissionReference.NativeImagerTest do
  use ExUnit.Case, async: false
  @moduletag :integration
  alias Orbital.Astro.Propagators.J2.Batch
  alias Orbital.MissionAnalysis.{Budget, Native}
  alias Orbital.MissionReference.{Attitude.Reference, ImagingStudy}

  test "imager discovery and finite-Sun replay need no reflector library" do
    refute Orbital.Reflector.Models.Illumination.Native.available()

    for {module, directory, name} <- [
          {Native, "../orbital_mission_analysis/native/platform", "orbital_platform"},
          {Batch, "../orbital_astro/native/j2_batch", "orbital_j2_batch"}
        ],
        not module.available?() do
      {_, 0} = System.cmd(Path.expand(directory <> "/build"), [], stderr_to_stdout: true)
      path = Path.expand(directory <> "/target/release/lib" <> name)
      :ok = if module == Batch, do: Batch.load(path), else: Native.load!(path)
    end

    {mission, study} = ImagingStudy.inputs!(1, 12)

    options =
      Keyword.merge(ImagingStudy.options(mission), prepare_backend: :native, path_kernel: :native)

    {report, times} = Budget.with_stage_times(fn -> Reference.run!(mission, study, options) end)
    assert report["evidence_replay"]["native_prepared_assets"] == 1
    assert report["activities"] != []
    assert Map.get(times, "solar_contact_native", 0) > 0, inspect(times)
    # The recorder needs scalar callbacks. Exercise the battery-only fast
    # path on the same imager trajectory and pointing phases.
    power = update_in(study, ["resources", "assets", "demo-1"], fn [battery, _] -> [battery] end)

    {_, times} =
      Budget.with_stage_times(fn ->
        Reference.run!(mission, power, Keyword.put(options, :idle_battery_bounds, true))
      end)

    assert Map.get(times, "battery_native_hold", 0) > 0, inspect(times)
    refute Orbital.Reflector.Models.Illumination.Native.available()
  end
end
