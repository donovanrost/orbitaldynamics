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

  test "alternative matches and first-of fallback sources" do
    declaration = %{
      prefix: "m_",
      match: [%{"scope" => "m"}, %{"type" => "m_review"}],
      fields: [
        {"fuel", {:first, %{"field" => "fuel"}, ["fuel", "value"]}},
        {"scopes", "scope"}
      ]
    }

    risks = [
      %{"type" => "m_review", "field" => "fuel", "value" => 1},
      %{"scope" => "m", "field" => "fuel", "fuel" => 2, "value" => 3},
      %{"scope" => "m", "field" => "power", "value" => 9},
      %{"scope" => "other", "field" => "fuel", "fuel" => 7}
    ]

    assert Context.context(declaration, risks) == %{"m_fuel" => [1, 2], "m_scopes" => ["m"]}

    assert Context.field_pairs(declaration) == [
             {"m_fuel", {:first, %{"field" => "fuel"}, ["fuel", "value"]}},
             {"m_scopes", "scope"}
           ]
  end
end
