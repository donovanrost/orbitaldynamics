defmodule Orbital.Link.Atmosphere.Climatology.Pack do
  @moduledoc false
  alias Orbital.Artifact.Encoding
  alias Orbital.Link.Atmosphere.Climatology.{Products, Reader}
  defstruct [:grids, :manifest, :ref, :products, :range, rain_edition: "P.837-8"]

  def prepare(dir, opts) do
    opts =
      Keyword.validate!(opts, products: Products.default(), range: :site, rain_edition: "P.837-8")

    products = opts[:products]
    range = opts[:range]
    rain = opts[:rain_edition]

    with :ok <- validate(products, range, rain) do
      specs = Products.specs(products, range)

      specs
      |> Task.async_stream(
        fn s ->
          case File.read(Path.join(dir, s.name)) do
            {:ok, bytes} -> Reader.parse(bytes, s)
            {:error, reason} -> {:error, {s.name, reason}}
          end
        end,
        max_concurrency: min(System.schedulers_online(), 5),
        timeout: :infinity
      )
      |> Enum.reduce_while([], fn
        {:ok, {:ok, g}}, acc -> {:cont, [g | acc]}
        {:ok, error}, _ -> {:halt, error}
      end)
      |> case do
        {:error, _} = error -> error
        grids -> {:ok, build(products, range, rain, specs, Enum.reverse(grids))}
      end
    end
  rescue
    ArgumentError -> {:error, :invalid_options}
  end

  defp validate(products, range, rain) do
    if rain in ["P.837-7", "P.837-8"] and is_list(products) and products != [] and
         Enum.uniq(products) == products and
         Enum.all?(products, &Map.has_key?(Products.editions(), &1)) and range in [:site, :all],
       do: :ok,
       else: {:error, :invalid_selection}
  end

  defp build(products, range, rain, specs, grids) do
    editions = %{Products.editions() | rain: rain}

    manifest =
      Map.new(specs, fn s ->
        {s.name, %{"edition" => editions[s.product], "sha256" => s.sha}}
      end)

    ref = "itu.maps.v1@sha256:" <> Encoding.sha256_hex(Encoding.canonical_json(manifest))

    %__MODULE__{
      products: Enum.sort(products),
      range: range,
      rain_edition: rain,
      manifest: manifest,
      ref: ref,
      grids: Map.new(Enum.zip(specs, grids), fn {s, g} -> {s.key, g} end)
    }
  end

  # Only selection and source pins are serialized. Geometry, codecs and array
  # lengths come exclusively from the local catalogue for this format version.
  def dump(pack) do
    header =
      Encoding.canonical_json(%{
        "products" => Enum.map(pack.products, &to_string/1),
        "range" => to_string(pack.range),
        "rain" => pack.rain_edition,
        "ref" => pack.ref
      })

    data = for s <- Products.specs(pack.products, pack.range), do: pack.grids[s.key].data
    body = [<<IO.iodata_length(header)::32>>, header, data]
    IO.iodata_to_binary(["ITU1", Encoding.sha256_hex(body), body])
  end

  def load(<<"ITU1", digest::binary-size(64), body::binary>>) do
    with ^digest <- Encoding.sha256_hex(body),
         <<len::32, header::binary-size(len), arrays::binary>> when len <= 4096 <- body,
         {:ok, %{"products" => names, "range" => r, "ref" => ref, "rain" => rain}}
         when is_list(names) <-
           JSON.decode(header),
         products =
           Enum.map(names, fn name ->
             Enum.find(Map.keys(Products.editions()), &(to_string(&1) == name))
           end),
         range = %{"site" => :site, "all" => :all}[r],
         :ok <- validate(products, range, rain),
         specs = Products.specs(products, range),
         {grids, <<>>} <- Enum.map_reduce(specs, arrays, &take_grid/2),
         %{ref: ^ref} = pack <- build(products, range, rain, specs, grids) do
      {:ok, pack}
    else
      _ -> {:error, :invalid_cache}
    end
  catch
    :short -> {:error, :invalid_cache}
  end

  def load(_), do: {:error, :invalid_cache}

  defp take_grid(%{grid: g}, arrays) do
    bytes =
      case g.encoding do
        :float -> 8
        {bits, _} -> div(bits, 8)
      end

    n = bytes * g.rows * g.cols

    case arrays do
      <<data::binary-size(^n), rest::binary>> -> {%{g | data: data}, rest}
      _ -> throw(:short)
    end
  end
end
