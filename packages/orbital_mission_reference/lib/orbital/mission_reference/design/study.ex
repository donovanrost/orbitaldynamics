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

    conditions = study["operating_conditions"]

    unless is_map(conditions) and
             MapSet.equal?(MapSet.new(Map.keys(designs)), MapSet.new(Map.keys(conditions))),
           do: raise(ArgumentError, "operating_conditions must name exactly the designed assets")

    operations = study["data_storage_operations"] || %{}

    if Enum.any?(Map.keys(designs), &Map.has_key?(operations, &1)),
      do: raise(ArgumentError, "data_storage_operations overlaps a designed asset")

    scale = get_in(study, ["horizon", "time_scale"])
    initial = {Map.drop(study, ["spacecraft_designs", "operating_conditions"]), %{}, %{}}

    {assets, {study, evidence, cache}} =
      Enum.map_reduce(mission["assets"], initial, fn asset, {study, refs, cache} = acc ->
        id = asset["id"]

        case Map.fetch(designs, id) do
          :error ->
            {asset, acc}

          {:ok, design} ->
            if Map.has_key?(asset, "dry_mass_kg"),
              do: raise(ArgumentError, "design overlaps authored dry_mass_kg for #{id}")

            digest = Encoding.content_digest(design)

            {compiled, fidelity_digest} =
              case Map.fetch(cache, digest) do
                {:ok, cached} ->
                  cached

                :error ->
                  compiled = unwrap!(Design.compile(design, snapshot), id)
                  {compiled, Encoding.content_digest(compiled.fidelity)}
              end

            result =
              unwrap!(
                Design.instantiate(compiled, conditions[id], asset: id, time_scale: scale),
                id
              )

            merged =
              Map.merge(asset["payloads"] || %{}, result.hardware["payloads"], fn name, _, _ ->
                raise ArgumentError, "design overlaps authored payload #{name} for #{id}"
              end)

            asset = Map.merge(asset, %{"payloads" => merged, "dry_mass_kg" => result.dry_mass_kg})
            study = install_resources!(study, id, result.hardware["resources"])

            study = install_loads!(study, id, result.evidence["mode_loads"])

            ref = %{
              "sha256" => compiled.fidelity["compilation_sha256"],
              "compilation" => compiled.evidence,
              "mass_budget" => compiled.mass_budget,
              "fidelity" => compiled.fidelity,
              "fidelity_sha256" => fidelity_digest,
              "study_binding" => result.evidence,
              "conditions_sha256" => result.evidence["conditions"]["sha256"]
            }

            {asset,
             {study, Map.put(refs, id, ref), Map.put(cache, digest, {compiled, fidelity_digest})}}
        end
      end)

    result = {Map.put(mission, "assets", assets), storage_operations!(study), evidence}

    if opts[:include_static] do
      static =
        Map.new(designs, fn {id, d} ->
          {compiled, _} = Map.fetch!(cache, Encoding.content_digest(d))
          {id, compiled.hardware}
        end)

      Tuple.insert_at(result, 3, static)
    else
      result
    end
  end

  def expand!(_, %{"spacecraft_designs" => _}, _),
    do: raise(ArgumentError, "spacecraft_designs must map asset ids to designs")

  def expand!(_, %{"operating_conditions" => _}, _),
    do: raise(ArgumentError, "operating_conditions requires spacecraft_designs")

  def expand!(mission, study, opts) do
    if Keyword.has_key?(opts, :catalog_snapshot),
      do: raise(ArgumentError, "catalog_snapshot requires spacecraft_designs")

    {mission, storage_operations!(study), nil}
  end

  defp unwrap!({:ok, value}, _), do: value

  defp unwrap!({:error, issues}, id),
    do: raise(ArgumentError, "invalid design or conditions for #{id}: #{inspect(issues)}")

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

  def require_effective!(study) do
    if Map.has_key?(study, "spacecraft_designs") or Map.has_key?(study, "operating_conditions"),
      do: raise(ArgumentError, "unexpanded design inputs in effective study")
  end

  defp install_loads!(study, _, nil), do: study

  defp install_loads!(study, id, %{"modes" => totals}) do
    path = ["path_constraints", "assets", id, "modes"]
    modes = get_in(study, path)

    unless is_map(modes) and MapSet.new(Map.keys(modes)) == MapSet.new(Map.keys(totals)),
      do: raise(ArgumentError, "equipment activities must cover declared modes for #{id}")

    installed =
      Map.new(modes, fn {name, params} ->
        if Map.has_key?(params, "power_load_w"),
          do: raise(ArgumentError, "design overlaps authored power_load_w for #{id}.#{name}")

        {name, Map.put(params, "power_load_w", totals[name]["power_load_w"])}
      end)

    put_in(study, path, installed)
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
