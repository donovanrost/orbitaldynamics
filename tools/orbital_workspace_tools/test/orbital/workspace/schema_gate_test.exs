defmodule Orbital.Workspace.SchemaGateTest do
  use ExUnit.Case, async: true
  alias Orbital.Workspace.SchemaGate

  test "a changed schema needs a new revision or a new contract" do
    before = manifest("sample.v1", 1, %{"type" => "string"})
    changed = %{"type" => "string", "minLength" => 1}
    assert :ok = SchemaGate.check!(before, before)

    assert_raise Mix.Error, ~r/sample.v1 needs a higher schema revision/, fn ->
      SchemaGate.check!(before, manifest("sample.v1", 1, changed))
    end

    assert :ok = SchemaGate.check!(before, manifest("sample.v1", 2, changed))
    assert :ok = SchemaGate.check!(before, manifest("sample.v2", 1, changed))
  end

  defp manifest(name, revision, schema) do
    digest = :crypto.hash(:sha256, JSON.encode!(schema)) |> Base.encode16(case: :lower)
    %{"schemas" => %{name => %{"revision" => revision, "sha256" => digest}}}
  end
end
