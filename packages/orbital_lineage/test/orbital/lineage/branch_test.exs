defmodule Orbital.Lineage.BranchTest do
  use ExUnit.Case, async: true

  alias Orbital.Lineage.Branch

  defp declaration do
    %{
      fragment: &(&1 |> to_string() |> String.replace(~r/[^a-z0-9]+/, "_")),
      id: {"derived_", ["station"]},
      label: {"Derived ", "station"},
      metadata: [{"status", "status"}],
      disambiguation: %{
        base_key: "base",
        identity_key: "identity",
        identity: {:first_stable, ["window"], &is_binary/1}
      }
    }
  end

  test "builds a branch around the event and none without one" do
    row = %{"station" => "gs-1", "status" => "short"}
    event = %{"type" => "gap"}

    assert [
             %{
               "id" => "derived_gs_1",
               "label" => "Derived gs-1",
               "events" => [^event],
               "metadata" => %{"status" => "short", "derived_source" => "path"}
             }
           ] = Branch.build(declaration(), row, event, "path")

    assert Branch.build(declaration(), row, nil, "path") == []
  end

  test "branches sharing an id get their identity appended" do
    branch = fn window ->
      %{"id" => "d", "events" => [%{"window" => window}], "metadata" => %{}}
    end

    assert [one, two, other] =
             Branch.disambiguate(
               [branch.("w1"), branch.("w 2"), %{"id" => "e", "events" => []}],
               declaration()
             )

    assert one["id"] == "d_w1"
    assert two["id"] == "d_w_2"
    assert two["metadata"] == %{"base" => "d", "identity" => "w_2"}
    assert other["id"] == "e"
  end

  test "joined identities and the duplicate pass" do
    joined = %{
      declaration()
      | disambiguation: %{
          only_prefix: "d",
          base_key: "base",
          identity_key: "identity",
          identity: {:join, ["a", "b"]},
          duplicate_pass: true
        }
    }

    same = %{"id" => "d", "events" => [%{"a" => "x", "b" => ["y"]}], "metadata" => %{}}
    none = %{"id" => "d", "events" => [], "metadata" => %{}}

    assert [first, second, third] = Branch.disambiguate([same, same, none], joined)
    assert first["id"] == "d_x_y_1"
    assert second["id"] == "d_x_y_2"
    assert third["id"] == "d_3"
  end
end
