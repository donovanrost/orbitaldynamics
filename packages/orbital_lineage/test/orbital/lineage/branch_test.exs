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

  test "the default fragment and metadata read from the event" do
    declaration = %{
      id: {"d_", ["a"]},
      label: {"D ", "a"},
      metadata: [{"seen", "x"}],
      metadata_from: :event,
      disambiguation: %{base_key: "b", identity_key: "i", identity: {:join, ["x"]}}
    }

    assert [branch] =
             Branch.build(declaration, %{"a" => "s p/ace", "x" => "row"}, %{"x" => 1}, "p")

    assert branch["id"] == "d_s_p_ace"
    assert branch["metadata"] == %{"seen" => 1, "derived_source" => "p"}

    assert Branch.fragment(nil) == "unnamed"
    assert Branch.fragment(:"a b") == "a_b"

    one = %{"id" => "d_k", "events" => [%{"x" => "u v"}], "metadata" => %{}}
    assert [%{"id" => "d_k_u_v"}, _] = Branch.disambiguate([one, one], declaration)
  end

  test "a list of events makes one branch" do
    declaration = %{id: {"d_", ["a"]}, label: {"D ", "a"}, metadata: [], disambiguation: %{}}

    assert [%{"events" => [%{"n" => 1}, %{"n" => 2}]}] =
             Branch.build(declaration, %{"a" => 1}, [%{"n" => 1}, %{"n" => 2}], "p")

    assert [] == Branch.build(declaration, %{"a" => 1}, [], "p")
  end
end
