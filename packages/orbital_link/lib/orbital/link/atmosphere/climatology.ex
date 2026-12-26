defmodule Orbital.Link.Atmosphere.Climatology do
  @moduledoc """
  Offline annual ITU-R digital maps. Prepare a directory of unmodified,
  uncompressed files once. The returned pack can be shared between processes.

  Locations are maps with `:latitude_deg`, `:longitude_deg` (east positive)
  and optionally either `:msl_km` or `:ellipsoid_km`. Without a height, the
  station lies on P.1511 terrain. All probabilities are percentages.
  """
  alias Orbital.Artifact.{Dataset, Encoding}
  alias Orbital.Link.Atmosphere.Site
  alias Orbital.Link.Atmosphere.Climatology.{Grid, Pack, Products, Statistics}
  import Statistics, only: [lookup: 2]

  @doc """
  Verify pinned files and prepare binary arrays. Defaults to the site
  products and the 5–50% levels. Use `range: :all` for all annual levels.
  Select a subset or add `:vapour` or `:lognormal` with `products:`.
  """
  def prepare(directory, opts \\ []), do: Pack.prepare(directory, opts)
  defdelegate default_products(), to: Products, as: :default
  defdelegate editions(), to: Products
  @doc "Serialize a locally prepared collection for reuse. Keep this data private."
  defdelegate dump(pack), to: Pack
  @doc "Check a trusted local cache for corruption and changes to the source pins."
  defdelegate load(bytes), to: Pack

  @doc """
  Construct a Site for Atmosphere.prepare/4 at the design exceedance p.
  Optional keyword arguments are `:gas_route` ("at_probability" or "mean")
  and `:sky_surface_temperature_k` (a local measurement).
  """
  def site(pack, location, p, opts \\ []) do
    extractor(pack, p, opts).(location)
  end

  @doc "Extract in input order, returning a separate success or error for each location."
  def sites(pack, locations, p, opts \\ []), do: Enum.map(locations, extractor(pack, p, opts))

  # Resolve files and probability brackets only once for the whole batch.
  defp extractor(pack, p, opts) do
    opts = Keyword.validate!(opts, gas_route: "at_probability", sky_surface_temperature_k: nil)
    route = opts[:gas_route]
    sky = opts[:sky_surface_temperature_k]

    cond do
      not is_number(p) or p < 0.01 or p > 50 ->
        throw(:probability_out_of_range)

      route not in ["mean", "at_probability"] ->
        throw(:invalid_gas_route)

      sky != nil and not (is_number(sky) and sky > 0) ->
        throw(:invalid_temperature)

      true ->
        q = max(5, p)
        gas = Statistics.gas_layers(pack.grids, if(route == "mean", do: :mean, else: q))
        cloud = Statistics.cloud_layers(pack.grids, q)

        fn location ->
          query(pack, location, fn g, lat, lon ->
            {h, source} = height(g, lat, lon, location)

            {{mp, mt, mr, _}, {sp, st, sr, v}} =
              Statistics.gas_at(g, gas, lat, lon, h)

            site = %Site{
              latitude: lat,
              height_difference: Grid.bilinear(lookup(g, :isotherm), lat, lon) + 0.36 - h,
              rain_rate: Grid.bilinear(lookup(g, :rain), lat, lon),
              nwet: Grid.bilinear(lookup(g, :wet), lat, lon),
              cloud_percent: q,
              liquid: Statistics.cloud_at(cloud, lat, lon),
              mean: {mp, mt, mr},
              surface: {sp, st, sr},
              column: v,
              gas_route: route,
              gas_percent: if(route == "at_probability", do: q),
              dataset: evidence(pack, lat, lon, h, source, p, route, sky)
            }

            Site.finish(site, sky)
          end)
        end
    end
  rescue
    ArgumentError -> fn _ -> {:error, :invalid_options} end
  catch
    reason -> fn _ -> {:error, reason} end
  end

  @doc """
  Query a single product without the combined model's 5% floor.
  Products are `:rain` (mm/h), `:isotherm` (km), `:wet` (N-units),
  `:terrain` and `:geoid` (metres), `:lognormal` (mL, sL and PL in percent),
  `{:cloud, p}` (kg/m²), `{:vapour, p}` (density in g/m³ and column in kg/m²)
  and `{:gas, p}` (mean and percentile tuples of hPa, K, g/m³ and kg/m²).
  """
  def lookup(pack, location, product) do
    query(pack, location, fn g, lat, lon ->
      case product do
        key when key in [:terrain, :geoid] ->
          Grid.bicubic(lookup(g, key), lat, lon)

        key when key in [:rain, :isotherm, :wet] ->
          Grid.bilinear(lookup(g, key), lat, lon)

        :lognormal ->
          Statistics.lognormal(g, lat, lon)

        {:cloud, p} when is_number(p) ->
          Statistics.cloud(g, lat, lon, p)

        {:gas, p} when is_number(p) ->
          Statistics.gas(g, lat, lon, elem(height(g, lat, lon, location), 0), p)

        {:vapour, p} when is_number(p) ->
          Statistics.vapour(g, lat, lon, elem(height(g, lat, lon, location), 0), p)

        _ ->
          throw(:invalid_product)
      end
    end)
  end

  defp query(%Pack{grids: grids}, %{latitude_deg: lat, longitude_deg: lon}, fun)
       when is_number(lat) and abs(lat) <= 90 and is_number(lon) do
    {:ok, fun.(grids, lat * 1.0, lon - 360.0 * floor((lon + 180) / 360))}
  rescue
    _ in [ArgumentError, MatchError, ArithmeticError] -> {:error, :invalid_site}
  catch
    reason -> {:error, reason}
  end

  defp query(_, _, _), do: {:error, :invalid_location}

  defp height(g, lat, lon, location) do
    case Map.take(location, [:msl_km, :ellipsoid_km]) do
      m when map_size(m) == 0 ->
        {Grid.bicubic(lookup(g, :terrain), lat, lon) / 1000, "terrain"}

      %{msl_km: h} = m when map_size(m) == 1 and is_number(h) ->
        {h * 1.0, "msl"}

      %{ellipsoid_km: h} = m when map_size(m) == 1 and is_number(h) ->
        {h - Grid.bicubic(lookup(g, :geoid), lat, lon) / 1000, "ellipsoid"}

      _ ->
        throw(:invalid_height)
    end
  end

  @fields %{
    "isotherm_0c_height_km" => "P.839-4",
    "median_nwet" => "P.453-14",
    "cloud_liquid_kg_m2" => "P.840-9",
    "mean_pressure_hpa" => "P.2145-0",
    "mean_temperature_k" => "P.2145-0",
    "mean_vapour_g_m3" => "P.2145-0",
    "integrated_vapour_kg_m2" => "P.2145-0"
  }
  @percentile Map.merge(@fields, %{
                "pressure_hpa" => "P.2145-0",
                "temperature_k" => "P.2145-0",
                "vapour_g_m3" => "P.2145-0"
              })
  # Keep identical attribution maps in the literal pool across a batch.
  for {route, fields} <- [{"mean", @fields}, {"at_probability", @percentile}],
      {source, height} <- [
        {"msl", "caller"},
        {"terrain", "P.1511-3"},
        {"ellipsoid", "caller + P.1511-3"}
      ],
      rain <- ["P.837-7", "P.837-8"],
      local <- [true, false] do
    fields = Map.put(fields, "rain_rate_001_mm_h", rain)
    fields = Map.put(fields, "station_height_km", height)
    fields = if local, do: Map.put(fields, "sky_surface_temperature_k", "caller"), else: fields

    defp attribution(unquote(route), unquote(source), unquote(rain), unquote(local)),
      do: unquote(Macro.escape(fields))
  end

  defp evidence(pack, lat, lon, h, source, p, route, sky) do
    request = %{
      "collection" => pack.ref,
      "latitude_deg" => lat,
      "longitude_deg" => lon,
      "station_height_km" => h,
      "height_source" => source,
      "exceedance_percent" => p * 1.0,
      "gas_route" => route,
      "sky_surface_temperature_k" => sky || :null,
      "version" => 1
    }

    # Fixed field order and big-endian binary64 keep site identity independent
    # of textual float formatting. Zero is reserved for absent local temperature.
    bytes =
      <<"itu.site/1", pack.ref::binary, 0, lat::float, lon::float, h::float, p::float,
        source::binary, 0, route::binary, 0, sky || 0::float>>

    fields = attribution(route, source, pack.rain_edition, sky != nil)

    %Dataset{
      kind: "itu.site",
      source: "ITU-R digital maps",
      version: "1",
      sha256: Encoding.sha256_hex(bytes),
      byte_count: byte_size(bytes),
      provenance: %{"request" => request, "fields" => fields}
    }
  end
end
