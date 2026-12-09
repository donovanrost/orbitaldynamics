defmodule Orbital.Evidence.StandardSuite do
  @moduledoc "Read and verify the exact fixture bytes used by the offline evidence runners."
  alias Orbital.Artifact.{Dataset, Encoding}
  @root Path.expand("../../../../orbital_fixtures/standard_suites", __DIR__)

  def load!(id) when id in ~w(erfa frames cara vallado), do: read!(Path.join(@root, id))

  def read!(directory) do
    raw = File.read!(Path.join(directory, "suite.json"))
    manifest = JSON.decode!(raw)
    pins = Map.fetch!(manifest, "members")

    unless Enum.sort(File.ls!(directory) -- ["suite.json"]) == Enum.sort(Map.keys(pins)),
      do: raise(ArgumentError, "standard suite member set differs from its manifest")

    members =
      Map.new(pins, fn {name, digest} ->
        bytes = File.read!(Path.join(directory, name))

        unless Encoding.sha256_hex(bytes) == digest,
          do: raise(ArgumentError, "SHA-256 mismatch for #{name}")

        {name, bytes}
      end)

    descriptor =
      Dataset.collection!(
        %{
          "kind" => "standard_suite." <> manifest["id"],
          "version" => manifest["version"],
          "source" => manifest["url"],
          "provenance" => Map.drop(manifest, ["members"])
        },
        Map.put(members, "suite.json", raw)
      )

    %{members: members, descriptor: descriptor}
  end

  def reference(%{descriptor: d}), do: %{"ref" => Dataset.ref(d), "version" => d.version}
end
