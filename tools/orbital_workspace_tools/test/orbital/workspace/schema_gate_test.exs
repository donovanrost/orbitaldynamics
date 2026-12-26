defmodule Orbital.Workspace.SchemaGateTest do
  use ExUnit.Case, async: true
  alias Orbital.Workspace.SchemaGate

  test "a changed schema needs a new revision or a new contract" do
    before = manifest("sample.v1", 1, %{"type" => "string"})
    changed = %{"type" => "string", "minLength" => 1}
    assert :ok = SchemaGate.check!(before, before)

    assert_raise Mix.Error, ~r/Higher schema revision.*sample.v1/, fn ->
      SchemaGate.check!(before, manifest("sample.v1", 1, changed))
    end

    assert :ok = SchemaGate.check!(before, manifest("sample.v1", 2, changed))
    assert :ok = SchemaGate.check!(before, manifest("sample.v2", 1, changed))
  end

  test "all affected contracts are reported together" do
    baseline = %{"revision" => 1, "sha256" => "old"}
    stale = %{baseline | "sha256" => "changed"}
    before = %{"schemas" => %{"b" => baseline, "a" => baseline}}
    after_change = %{"schemas" => %{"b" => stale, "a" => stale}}

    assert_raise Mix.Error, ~r/required for a, b/, fn ->
      SchemaGate.check!(before, after_change)
    end
  end

  defp manifest(name, revision, schema) do
    digest = :crypto.hash(:sha256, JSON.encode!(schema)) |> Base.encode16(case: :lower)
    %{"schemas" => %{name => %{"revision" => revision, "sha256" => digest}}}
  end
end
