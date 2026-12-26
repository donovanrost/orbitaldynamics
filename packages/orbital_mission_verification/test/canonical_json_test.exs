defmodule Orbital.MissionVerification.CanonicalJsonTest do
  use ExUnit.Case, async: true

  test "independent compact JSON profile vectors" do
    for row <- File.read!("../orbital_artifact/dev/canonical_json.json") |> :json.decode() do
      assert Orbital.MissionVerification.PlanValidation.Checker.digest(row["value"]) ==
               row["sha256"]
    end
  end
end
