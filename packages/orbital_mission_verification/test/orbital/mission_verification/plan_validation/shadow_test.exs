defmodule Orbital.MissionVerification.PlanValidation.ShadowTest do
  use ExUnit.Case, async: true
  alias Orbital.MissionVerification.PlanValidation.Battery

  test "a structural array needs geometry beyond the independent checker" do
    for storage <- ["energy", "equivalent_circuit"] do
      c = %{"storage" => storage, "generation" => %{"kind" => "solar_array", "structure" => []}}
      refute Battery.known?(c["generation"])

      assert {[%{"severity" => "unsupported", "code" => "battery_model_unsupported"}], %{}} =
               Battery.verify(c, [], %{}, [], "battery")
    end
  end
end
