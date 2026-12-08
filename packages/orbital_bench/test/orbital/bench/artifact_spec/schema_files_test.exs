defmodule Orbital.Bench.ArtifactSpec.SchemaFilesTest do
  @moduledoc """
  Every checked-in `schemas/<name>.schema.json` equals the JSON Schema derived from the spec
  that the aggregate catalogue resolves for `<name>`. `study_manifest.v2` is not derived from a spec, so it is skipped.
  """

  use ExUnit.Case, async: true

  @schemas Path.expand("../../../../schemas", __DIR__)

  @not_derived ["study_manifest.v2"]

  for file <- Enum.sort(Path.wildcard(Path.join(@schemas, "*.schema.json"))),
      name = file |> Path.basename() |> String.replace_suffix(".schema.json", ""),
      name not in @not_derived do
    test "#{name}: derived schema equals the checked-in schema file" do
      name = unquote(name)
      {:ok, derived} = Orbital.Artifact.JsonExport.json_schema(name)
      expected = @schemas |> Path.join("#{name}.schema.json") |> File.read!() |> JSON.decode!()

      assert derived |> JSON.encode!() |> JSON.decode!() == expected
    end
  end
end
