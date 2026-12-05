defmodule Orbital.Lineage.ContextTest do
  use ExUnit.Case, async: true

  alias Orbital.Lineage.Context

  @declaration %{
    prefix: "x_",
    match: %{"scope" => "x", ["type", "risk_type"] => "gap"},
    fields: [{"types", ["type", "risk_type"]}, {"stations", "station"}, {"windows", ["w", "ws"]}]
  }

  test "collects distinct values of the matching risks" do
    risks = [
      %{"scope" => "x", "type" => "gap", "station" => "a", "w" => "w1", "ws" => ["w2", "w1"]},
      %{scope: "x", risk_type: "gap", station: "b"},
      %{"scope" => "y", "type" => "gap", "station" => "z"},
      "not a risk"
    ]

    assert Context.context(@declaration, risks) == %{
             "x_types" => ["gap"],
             "x_stations" => ["a", "b"],
             "x_windows" => ["w1", "w2"]
           }

    assert Context.context_keys(@declaration) == ["x_types", "x_stations", "x_windows"]
    assert Context.context(@declaration, :none) == %{}
    assert Context.context(@declaration, []) == %{}
  end
end
