defmodule OrbitalWorkbench.Catalog.Component do
  @moduledoc "A resolved current catalog revision, identified in the editor by its stable UUID."
  alias Orbital.Artifact.Encoding
  alias Orbital.Components.{Binding, Record}
  defstruct [:id, :origin, :name, :kind, :revision, :record, :bindings, :pins, :sha256, :values]

  def new(id, origin, r, bs) do
    pins =
      for b <- bs, do: Map.put(Map.take(b, ~w(id binding_revision)), "sha256", Binding.digest(b))

    values =
      for b <- bs,
          {key, p} <- b["parameters"],
          into: %{},
          do: {key, r["facts"][p["fact"]][p["statistic"]]}

    %__MODULE__{
      id: id,
      origin: origin,
      name: r["part"]["name"] || r["part"]["part_number"],
      kind: r["kind"],
      revision: r["record_revision"],
      record: r,
      bindings: bs,
      pins: pins,
      sha256: Encoding.content_digest([r, bs]),
      values: values
    }
  end

  def selections(c), do: Map.new(c.bindings, &{&1["model"]["variant"], &1["parameters"]})

  def placement(c) do
    Enum.find_value(c.bindings, fn b ->
      case b["model"]["id"] do
        "mission_analysis.resource.reaction_wheels" -> %{"axis" => [1, 0, 0]}
        "mission_analysis.resource_generation.solar_array" -> %{"normal" => [0, 0, -1]}
        _ -> nil
      end
    end)
  end

  def revision_row(c) do
    %{
      component_id: c.id,
      record_id: c.record["id"],
      record_revision: c.revision,
      kind: c.kind,
      sha256: Record.digest(c.record),
      content_hash: c.sha256,
      record: bytes(c.record),
      bindings: bytes(c.bindings)
    }
  end

  def bytes(value), do: IO.iodata_to_binary(Encoding.canonical_json(value))
end
