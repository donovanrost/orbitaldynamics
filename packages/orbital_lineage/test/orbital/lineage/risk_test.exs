defmodule Orbital.Lineage.RiskTest do
  use ExUnit.Case, async: true

  alias Orbital.Lineage.Risk

  @declaration %{
    gate: [[{true, "pressure"}]],
    rows: [
      %{
        name: :single,
        fields: %{
          "type" => {:const, "t"},
          "stations" => {:keys, "counts"},
          "copied" => {:copy, "paths"},
          "none" => {:copy, "absent"}
        }
      },
      %{
        name: :expanded,
        expand: "ids_by_status",
        bind: %{expired: {:found_in, "ids_by_expiry"}},
        skip_unless: {:expired, ["expired"]},
        fields: %{
          "id" => :item,
          "status" => :group,
          "ids" => {:list, :item},
          "res" => {:indexed, "res_by_status"},
          "expiry" => {:bound, :expired},
          "reason" => {:text, ["gone ", {:bound, :expired}, " for ", :item]}
        }
      }
    ]
  }

  test "the gate decides, rows are built and nil fields dropped" do
    summary = %{
      "pressure" => true,
      "counts" => %{"b" => 1, "a" => 2},
      "paths" => ["p"],
      "ids_by_status" => %{"open" => ["c1", "c2"]},
      "ids_by_expiry" => %{"expired" => ["c2"], "ok" => ["c1"]},
      "res_by_status" => %{"open" => ["r1"]}
    }

    assert [single, expanded] = Risk.rows(@declaration, summary)
    assert single == %{"type" => "t", "stations" => ["a", "b"], "copied" => ["p"]}

    assert expanded == %{
             "id" => "c2",
             "status" => "open",
             "ids" => ["c2"],
             "res" => "r1",
             "expiry" => "expired",
             "reason" => "gone expired for c2"
           }

    assert Risk.rows(@declaration, %{"pressure" => false}) == []
  end
end
