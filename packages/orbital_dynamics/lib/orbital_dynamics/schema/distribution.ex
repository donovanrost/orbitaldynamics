defmodule OrbitalDynamics.Schema.Distribution do
  @moduledoc "Deterministic, self-contained JSON Schema files and their versioned index."

  alias Orbital.Artifact.{Dataset, Encoding, SafeOutput, Spec.Publication}
  alias OrbitalDynamics.Schema

  @base "https://orbital-dynamics.local/schemas/"
  @draft "https://json-schema.org/draft/2020-12/schema"

  def files do
    contracts = Schema.contracts()
    policy = Schema.compatibility_policy()
    identity = Schema.identity_policy()

    versions = %{
      "compatibility_policy_version" => policy["policy_version"],
      "identity_policy_version" => identity["policy_version"]
    }

    entries =
      for {name, %{"spec_module" => module}} <- contracts do
        spec = module.__spec__()

        metadata =
          Map.merge(versions, %{
            "schema_contract" => name,
            "artifact_family" => spec.family,
            "schema_version" => spec.version
          })

        header = %{
          "$id" => @base <> name <> ".schema.json",
          "$schema" => @draft,
          "title" => "OrbitalDynamics " <> name,
          "x-orbital-dynamics" => metadata
        }

        entry(name, spec.revision, Publication.document(spec, contracts, header))
      end

    extras = [
      entry("study_manifest.v3", 2, study_manifest()),
      entry("dataset", 1, dataset("dataset", Dataset.schema())),
      entry("truth_dataset", 1, dataset("truth_dataset", Dataset.Bundle.schema()))
    ]

    all = entries ++ extras

    manifest = %{
      "schema_contract" => "orbital_dynamics.schema_bundle.v1",
      "compatibility_policy" => policy,
      "identity_policy" => identity,
      "schemas" => Map.new(all, fn {name, info, _} -> {name, info} end)
    }

    Map.new(all, fn {_, info, bytes} -> {info["file"], bytes} end)
    |> Map.put("manifest.json", encode(manifest))
  end

  defp dataset(name, schema),
    do: Map.merge(schema, %{"$schema" => @draft, "$id" => @base <> name <> ".schema.json"})

  defp study_manifest do
    Schema.StudyManifest.json_schema()
    |> strip_inline_metadata()
    |> Publication.compact()
  end

  defp strip_inline_metadata(map) when is_map(map) do
    map
    |> Map.drop(["$defs", "x-orbital-dynamics"])
    |> Map.new(fn {k, v} -> {k, strip_inline_metadata(v)} end)
  end

  defp strip_inline_metadata(list) when is_list(list),
    do: Enum.map(list, &strip_inline_metadata/1)

  defp strip_inline_metadata(value), do: value

  defp entry(name, revision, doc) do
    bytes = encode(doc)

    detection =
      if "schema_contract" in Map.get(doc, "required", []) and
           get_in(doc, ["properties", "schema_contract", "const"]) == name,
         do: "instance_schema_contract",
         else: "explicit"

    info = %{
      "file" => name <> ".schema.json",
      "$id" => doc["$id"],
      "revision" => revision,
      "sha256" => Encoding.sha256_hex(bytes),
      "detection" => detection,
      "schema_version" =>
        get_in(doc, ["x-orbital-dynamics", "schema_version"]) ||
          get_in(doc, ["properties", "schema_version", "const"])
    }

    {name, info, bytes}
  end

  defp encode(value), do: IO.iodata_to_binary([Encoding.canonical_json(value), ?\n])

  def publish!(directory, check?) do
    files = files()

    for {name, bytes} <- files do
      path = Path.join(directory, name)

      if check? do
        unless File.read(path) == {:ok, bytes}, do: raise("stale schema export: #{path}")
      else
        SafeOutput.write!(path, bytes)
      end
    end

    if check? do
      extra =
        (Path.wildcard(Path.join(directory, "*.json")) |> Enum.map(&Path.basename/1)) --
          Map.keys(files)

      if extra != [], do: raise("unexpected schema files: #{inspect(extra)}")
    end

    :ok
  end
end
