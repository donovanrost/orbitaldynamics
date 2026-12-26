defmodule Orbital.MissionVerification.CanonicalJsonTest do
  use ExUnit.Case, async: true

  test "independent compact JSON profile vectors" do
    for row <- File.read!("../orbital_artifact/dev/canonical_json.json") |> :json.decode() do
      value =
        case row do
          %{"value" => value} ->
            value

          %{"binary64" => bits} ->
            Enum.map(bits, fn hex ->
              <<x::float>> = Base.decode16!(hex, case: :lower)
              x
            end)
        end

      assert Orbital.MissionVerification.PlanValidation.Checker.digest(value) ==
               row["sha256"]
    end
  end
end
