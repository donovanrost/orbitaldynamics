defmodule Orbital.Bench.ArtifactSpec.SchemaFilesTest do
  use ExUnit.Case, async: true

  alias Orbital.Artifact.{Dataset, Spec.Publication}

  @schemas Path.expand("../../../../schemas", __DIR__)

  for file <- Path.wildcard(Path.join(@schemas, "*.schema.json")),
      name = Path.basename(file, ".schema.json"),
      name not in ["study_manifest.v3", "tracking_input.v1"] do
    test "#{name}: published schema matches its spec" do
      name = unquote(name)
      expected = File.read!(unquote(file)) |> JSON.decode!()

      assert derive(name) |> :json.encode() |> IO.iodata_to_binary() |> JSON.decode!() ==
               Map.drop(expected, ["$id", "$schema", "title", "x-orbital-dynamics"])
    end
  end

  defp derive("dataset"), do: Dataset.schema()
  defp derive("truth_dataset"), do: Dataset.Bundle.schema()

  defp derive(name) do
    contracts = Orbital.Artifact.Catalog.contracts()
    module = contracts[name]["spec_module"]
    Publication.document(module.__spec__(), contracts, %{})
  end
end
