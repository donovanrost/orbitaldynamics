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

  test "copied fields, ordered bindings and computed expressions" do
    declaration = %{
      gate: [],
      rows: [
        %{
          name: :event,
          copy: ["a", "missing"],
          bind: [
            levels: {:keys, "level_counts"},
            top: {:priority, {:bound, :levels}, ["blocked", "review"]}
          ],
          merge: fn summary -> %{("dynamic_" <> summary["suffix"]) => 1} end,
          fields: %{
            "top" => {:bound, :top},
            "severity" =>
              {:if_any_in, [{:bound, :top}, {:copy, "status"}], ["blocked"], {:const, "high"},
               {:const, "medium"}},
            "ids" => {:union, [{:copy, "ids"}, {:values, "ids_by_x"}, {:keys, "level_counts"}]},
            "reason" => {:first, [{:copy, "reason"}, {:const, "default"}]},
            "text" => {:text, ["n=", {:copy, "n"}, "/", {:copy, "none"}]},
            "fun" => {:fun, fn summary -> summary["n"] * 2 end},
            "except" => {:keys_except, "level_counts", ["other"]},
            "nested" => {:union, [{:nested_values, "routes", "ids"}]},
            "tokens" => {:tokens, [{"n", "has_n"}, {"zero", "has_zero"}]},
            "cond" =>
              {:cond,
               [{[{:positive, "zero"}], {:const, "z"}}, {[{:positive, "n"}], {:const, "n"}}],
               {:const, "none"}}
          },
          keys: %{"level_names" => "level_counts"}
        }
      ]
    }

    summary = %{
      "a" => 1,
      "suffix" => "k",
      "level_counts" => %{"review" => 1, "other" => 2},
      "status" => "ok",
      "ids" => ["z"],
      "ids_by_x" => %{"p" => ["y", "z"], "q" => ["x"]},
      "n" => 4,
      "routes" => %{"x" => %{"ids" => ["b", "a"]}, "y" => %{"ids" => "a"}, "z" => :junk}
    }

    assert [row] = Risk.rows(declaration, summary)

    assert row == %{
             "a" => 1,
             "dynamic_k" => 1,
             "top" => "review",
             "severity" => "medium",
             "ids" => ["other", "review", "x", "y", "z"],
             "reason" => "default",
             "text" => "n=4/",
             "fun" => 8,
             "except" => ["review"],
             "nested" => ["a", "b"],
             "tokens" => ["has_n"],
             "cond" => "n",
             "level_names" => ["other", "review"]
           }

    assert [%{"severity" => "high"}] =
             Risk.rows(declaration, Map.put(summary, "status", "blocked"))

    assert Risk.rows(declaration, nil) == []
  end
end
