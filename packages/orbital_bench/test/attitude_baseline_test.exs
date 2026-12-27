defmodule Orbital.Bench.AttitudeBaselineTest do
  use ExUnit.Case, async: false
  alias Orbital.Bench.AttitudeBaseline

  defp batch(mode) do
    AttitudeBaseline.with_workers(mode, fn pools ->
      rows = AttitudeBaseline.run(pools, :short, 16).rows
      assert Enum.map(rows, & &1.index) == Enum.to_list(0..15)

      assert Enum.frequencies_by(rows, & &1.worker) ==
               Map.new(pools, &{node(&1), div(16, length(pools))})

      Enum.map(rows, & &1.digest)
    end)
  end

  test "local supervised acquisitions repeat in index order" do
    digests = batch(:local)
    assert digests == batch(:local)

    if System.get_env("ATTITUDE_EXACT") == "1" do
      for {digest, index} <- Enum.with_index(digests) do
        file = "../orbital_attitude/test/fixtures/dynamics_baseline/acquisition_#{index}.json"
        assert digest == :json.decode(File.read!(file))["output"]["sha256"]
      end
    end
  end

  @tag :integration
  test "both loopback workers reproduce local scientific bytes" do
    assert batch(:local) == batch(:peers)
  end
end
