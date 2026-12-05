defmodule OrbitalDynamics.MissionAnalysis.Path.Checks.ReflectedBeamTest do
  use ExUnit.Case, async: true
  alias OrbitalDynamics.MissionAnalysis.Path.{Check, Checks.ReflectedBeam}

  test "contributes an empty beam-proof table when there is no refinement" do
    assert Check.interval_proofs(ReflectedBeam, %{}, %{id: "a"}, %{}, %{}) ==
             [{"beam_interval_proofs", "beam_interval_proof_index", []}]
  end

  test "interval proofs only apply to a reflecting mode" do
    assert ReflectedBeam.interval_proof_applies?(%{
             "parameters" => %{"optical_behavior" => "reflecting"}
           })

    refute ReflectedBeam.interval_proof_applies?(%{
             "parameters" => %{"optical_behavior" => "absorbing"}
           })
  end
end
