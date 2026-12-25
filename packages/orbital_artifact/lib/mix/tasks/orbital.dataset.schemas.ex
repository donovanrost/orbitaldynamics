defmodule Mix.Tasks.Orbital.Dataset.Schemas do
  use Mix.Task
  @shortdoc "Export the reference dataset and sealed collection schemas"
  alias Orbital.Artifact.{Dataset, Encoding, SafeOutput}

  @impl true
  def run([dir]) do
    for {name, schema} <- [
          {"dataset", Dataset.schema()},
          {"truth_dataset", Dataset.Bundle.schema()}
        ] do
      document = Map.put(schema, "$schema", "https://json-schema.org/draft/2020-12/schema")

      SafeOutput.write!(
        Path.expand(name <> ".schema.json", dir),
        IO.iodata_to_binary([Encoding.canonical_json(document), "\n"])
      )
    end
  end
end
