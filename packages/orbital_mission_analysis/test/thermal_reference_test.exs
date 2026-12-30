defmodule Orbital.MissionAnalysis.ThermalReferenceTest do
  use ExUnit.Case, async: true
  alias Orbital.MissionAnalysis.ThermalFixture

  test "individual Elixir steps match the shared thermal replay vectors" do
    lines =
      File.read!("test/fixtures/thermal_network.txt")
      |> String.split("\n", trim: true)
      |> Enum.reject(&String.starts_with?(&1, "#"))

    assert ThermalFixture.reference() == lines
  end
end
