defmodule Orbital.Bench.ArtifactSpec.SchemaFilesTest do
  @moduledoc """
  Check standalone dataset schemas and the schemas derived from the aggregate catalogue. `study_manifest.v2` is not derived from a spec, so it is skipped.
  """

  use ExUnit.Case, async: true

  @schemas Path.expand("../../../../schemas", __DIR__)

  @not_derived ["study_manifest.v2"]

  for file <- Enum.sort(Path.wildcard(Path.join(@schemas, "*.schema.json"))),
      name = file |> Path.basename() |> String.replace_suffix(".schema.json", ""),
      name not in @not_derived do
    test "#{name}: derived schema equals the checked-in schema file" do
      name = unquote(name)
      {:ok, derived} = derive(name)
      expected = @schemas |> Path.join("#{name}.schema.json") |> File.read!() |> JSON.decode!()

      assert derived |> JSON.encode!() |> JSON.decode!() == expected
    end
  end

  defp derive("dataset"), do: standalone(Orbital.Artifact.Dataset.schema())
  defp derive("truth_dataset"), do: standalone(Orbital.Artifact.Dataset.Bundle.schema())
  defp derive(name), do: Orbital.Artifact.JsonExport.json_schema(name)

  defp standalone(schema),
    do: {:ok, Map.put(schema, "$schema", "https://json-schema.org/draft/2020-12/schema")}
end
