defmodule Orbital.MissionReference.Design.Study do
  @moduledoc false
  alias Orbital.Artifact.Encoding
  alias Orbital.MissionReference.Design

  def expand!(mission, %{"spacecraft_designs" => designs} = study, opts) when is_map(designs) do
    snapshot = Keyword.fetch!(opts, :catalog_snapshot)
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
              {:ok, %{hardware: hardware, evidence: evidence}} ->
                payloads = Map.get(asset, "payloads", %{})

                merged =
                  Map.merge(payloads, hardware["payloads"], fn name, _, _ ->
                    raise ArgumentError, "design overlaps authored payload #{name} for #{id}"
                  end)

                study = install_resources!(study, id, hardware["resources"])
                ref = %{"sha256" => Encoding.content_digest(evidence), "compilation" => evidence}
                {Map.put(asset, "payloads", merged), {study, Map.put(refs, id, ref)}}

              {:error, issues} ->
                raise ArgumentError, "invalid design for #{id}: #{inspect(issues)}"
            end
        end
      end)

    {Map.put(mission, "assets", assets), study, evidence}
  end

  def expand!(_, %{"spacecraft_designs" => _}, _),
    do: raise(ArgumentError, "spacecraft_designs must map asset ids to designs")

  def expand!(mission, study, _opts), do: {mission, study, nil}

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
