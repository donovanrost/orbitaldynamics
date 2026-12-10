defmodule Orbital.MissionReference.Design.Study do
  @moduledoc false
  alias Orbital.Artifact.Encoding
  alias Orbital.MissionReference.Design

  def expand!(mission, %{"spacecraft_designs" => designs} = study, opts) when is_map(designs) do
    snapshot =
      opts[:catalog_snapshot] ||
        raise ArgumentError, "spacecraft_designs requires the catalog_snapshot option"

    ids = Enum.map(mission["assets"], & &1["id"])
    unless Map.keys(designs) -- ids == [], do: raise(ArgumentError, "design names unknown asset")

    {assets, {study, evidence}} =
      Enum.map_reduce(mission["assets"], {Map.delete(study, "spacecraft_designs"), %{}}, fn asset,
                                                                                            {study,
                                                                                             refs} ->
        id = asset["id"]

        case Map.fetch(designs, id) do
          :error ->
            {asset, {study, refs}}

          {:ok, design} ->
            case Design.compile(design, snapshot) do
              {:ok, %{hardware: hardware, evidence: evidence, fidelity: fidelity}} ->
                payloads = Map.get(asset, "payloads", %{})

                merged =
                  Map.merge(payloads, hardware["payloads"], fn name, _, _ ->
                    raise ArgumentError, "design overlaps authored payload #{name} for #{id}"
                  end)

                study = install_resources!(study, id, hardware["resources"])

                ref = %{
                  "sha256" => fidelity["compilation_sha256"],
                  "compilation" => evidence,
                  "fidelity" => fidelity,
                  "fidelity_sha256" => Encoding.content_digest(fidelity)
                }

                {Map.put(asset, "payloads", merged), {study, Map.put(refs, id, ref)}}

              {:error, issues} ->
                raise ArgumentError, "invalid design for #{id}: #{inspect(issues)}"
            end
        end
      end)

    {Map.put(mission, "assets", assets), storage_operations!(study), evidence}
  end

  def expand!(_, %{"spacecraft_designs" => _}, _),
    do: raise(ArgumentError, "spacecraft_designs must map asset ids to designs")

  def expand!(mission, study, opts) do
    if Keyword.has_key?(opts, :catalog_snapshot),
      do: raise(ArgumentError, "catalog_snapshot requires spacecraft_designs")

    {mission, storage_operations!(study), nil}
  end

  def storage_operations!(%{"data_storage_operations" => operations} = study)
      when is_map(operations) do
    Enum.reduce(operations, Map.delete(study, "data_storage_operations"), fn {asset, values},
                                                                             acc ->
      scale = get_in(study, ["horizon", "time_scale"])
      values = Orbital.MissionReference.Design.AllocatedPasses.expand!(values, asset, scale)
      models = get_in(acc, ["resources", "assets", asset]) || []

      unless is_map(values) and Map.keys(values) -- ~w(initial_bit downlink_contacts) == [],
        do: raise(ArgumentError, "invalid data storage operating inputs for #{asset}")

      unless Enum.count(models, &(&1["model"] == "data_storage")) == 1,
        do: raise(ArgumentError, "storage operating inputs require one recorder for #{asset}")

      rows =
        Enum.map(models, fn
          %{"model" => "data_storage"} = row ->
            update_in(
              row["configuration"],
              &Map.merge(&1, values, fn key, _, _ ->
                raise ArgumentError, "storage operating input overlaps #{key} for #{asset}"
              end)
            )

          row ->
            row
        end)

      put_in(acc, ["resources", "assets", asset], rows)
    end)
  end

  def storage_operations!(%{"data_storage_operations" => _}),
    do: raise(ArgumentError, "data_storage_operations must map asset ids to inputs")

  def storage_operations!(study), do: study

  def require_authored!(study, report \\ %{}) do
    if match?(%{"spacecraft_designs" => _}, study) or match?(%{"design_provenance" => _}, report),
      do: raise(ArgumentError, "compiled spacecraft designs are unsupported in this workflow")
  end

  defp install_resources!(study, _, []), do: study

  defp install_resources!(%{"resources" => %{"assets" => assets}} = study, id, rows)
       when is_map(assets) do
    if Map.has_key?(assets, id),
      do: raise(ArgumentError, "design overlaps authored resource list for #{id}")

    put_in(study, ["resources", "assets", id], rows)
  end

  defp install_resources!(_, _, _),
    do: raise(ArgumentError, "compiled resources require study resource integration settings")
end
