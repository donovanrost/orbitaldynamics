defmodule OrbitalDynamics.MissionAnalysis.PlanValidation.OutputDirectoryTest do
  use ExUnit.Case, async: true
  alias OrbitalDynamics.MissionAnalysis.PlanValidation.{CommandLimits, OutputDirectory}

  @moduletag :tmp_dir

  test "accepts a fresh directory and refuses inputs and existing outputs", %{tmp_dir: dir} do
    input = Path.join(dir, "validation.json")
    assert OutputDirectory.directory!(dir, ["validation.json"], []) == dir

    assert_raise Mix.Error, ~r/must not overwrite an input/, fn ->
      OutputDirectory.directory!(dir, ["validation.json"], [input])
    end

    File.write!(input, "{}")

    assert_raise Mix.Error, ~r/already exist/, fn ->
      OutputDirectory.directory!(dir, ["validation.json"], [])
    end
  end

  test "command limits are positive integers" do
    for limit <- [:max_contacts, :max_calendar, :max_requirements] do
      assert apply(CommandLimits, limit, []) > 0
    end
  end
end
