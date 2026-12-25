defmodule Orbital.Astro.Environment.SourceBoundProvider do
  @moduledoc """
  Offline, finite-coverage campaign Sun and Earth-orientation provider.

  A table is loaded only after exact-byte SHA-256 verification. The loader binds
  the provider, dataset revision, body, frames, time scale, interpolation policy,
  declared coverage, source-product records, and strictly ordered daily samples
  into an immutable dataset value. Runtime fetches never reopen the file or call
  a network service.

  Sun direction is derived by linearly interpolating the adjacent geocentric
  Cartesian source vectors and normalizing the result. Earth orientation uses
  the IAU 2006/2000A CIO transformation and the archived Bulletin B records.
  """

  @behaviour Orbital.Astro.Environment.Provider

  alias Orbital.Astro.EarthOrientation.{Series, Timeline, Model}
  alias Orbital.Foundation.{Frame, Epoch}
  alias Orbital.{Astro.InputIntegrity, Foundation.Vector3}

  @impl Orbital.Astro.Environment.Provider
  def id, do: "campaign_environment_provider"

  @schema_contract "campaign_environment_table.v1"
  @provider_id "environment.provider.campaign.jpl_de441_iers_finals2000a"
  @table_id "campaign_environment:jpl_de441_iers_finals2000a:2026-01-01_2026-01-04:v3"
  @provider_revision "campaign_environment_provider.v3"
  @dataset_revision "jpl_de441__iers_finals2000a_2026-08-13.v3"
  @earth_fixed_frame "itrf"
  @table_sha256 "fd5061bef7b72121ea6eb7ba06fe5046b48cce0560f456cc717c08b076b46e63"
  @horizons_extracted_payload_sha256 "b8daa37d9404d73f7eb5551bfe8f71f6561c85f9972b96aab807a83a67c3c9ca"
  @dataset_semantic_sha256 "0f34b8a7461c01fe7dabf74aac29afd2865448ecc42155ffd0d87865a190afda"
  @validated_dataset_key {__MODULE__, :validated_dataset}

  @j2000_mjd_utc 51_544.5
  @seconds_per_day 86_400.0
  @era_at_j2000_turns 0.779_057_273_264_0
  @era_rate_turns_per_ut1_day 1.002_737_811_911_354_6
  @two_pi 2.0 * :math.pi()
  @sha256_regex ~r/\A[0-9a-f]{64}\z/

  @source_identities [
    %{
      "product_id" => "JPL Horizons geocentric Sun vector response; target 10; center 500@399",
      "source_revision" => "DE441",
      "source_url" =>
        "https://ssd.jpl.nasa.gov/api/horizons.api?format=text&COMMAND=%2710%27&OBJ_DATA=%27YES%27&MAKE_EPHEM=%27YES%27&EPHEM_TYPE=%27VECTORS%27&CENTER=%27500%40399%27&START_TIME=%272026-01-01%27&STOP_TIME=%272026-01-04%27&STEP_SIZE=%271+d%27&TIME_TYPE=%27UT%27&TIME_DIGITS=%27SECONDS%27&REF_SYSTEM=%27ICRF%27&REF_PLANE=%27FRAME%27&OUT_UNITS=%27KM-S%27&VEC_TABLE=%271%27&VEC_CORR=%27NONE%27&CSV_FORMAT=%27YES%27&VEC_LABELS=%27YES%27",
      "response_sha256" => "df5082ca82ce63f7d89a5ac3cff8c729c210695f72830fe2b2990f310de8ed64",
      "extracted_payload_sha256" => @horizons_extracted_payload_sha256
    },
    %{
      "product_id" => "finals2000A.all; Bulletin B final PM-x, PM-y, and UT1-UTC columns",
      "source_revision" => "HTTP Last-Modified Thu, 13 Aug 2026 17:57:55 GMT",
      "source_url" => "https://maia.usno.navy.mil/ser7/finals2000A.all",
      "response_sha256" => "b3f879d81c507f67dd14aba056bd67f54bb65c19fe563eebaf70d079ad700994"
    },
    %{
      "product_id" =>
        "IERS Conventions (2010), updated Chapter 5, equation 5.14 Earth Rotation Angle relation",
      "source_revision" => "HTTP Last-Modified Wed, 26 Dec 2018 19:58:59 GMT",
      "source_url" => "https://iers-conventions.obspm.fr/content/chapter5/icc5.pdf",
      "response_sha256" => "9ec6fac43f7037ff43896539d759333fc7e6007176cd72043b38d71cfd3e69c0"
    }
  ]

  @known_limits [
    "finite four-day campaign table only",
    "Daily Sun vectors use linear interpolation; Earth orientation uses daily Bulletin B records.",
    "JPL ICRF axes are treated separately as an approximation to repository ECI J2000 with the documented approximately 0.02 arcsecond alignment limit",
    "geometric Sun direction only; no light-time, aberration, solar range, or penumbra model",
    "Excess length of day is derived from UT1 minus TAI.",
    "Subdaily corrections include ocean tides and polar libration. UT1 libration is excluded.",
    "source binding is not the Domain 18 external numerical acceptance case"
  ]

  defmodule Dataset do
    @moduledoc false

    @enforce_keys [
      :table_id,
      :provider_id,
      :provider_revision,
      :dataset_revision,
      :body,
      :source_inertial_frame,
      :provider_inertial_frame,
      :earth_fixed_frame,
      :time_scale,
      :interpolation,
      :sample_interval_s,
      :coverage,
      :samples,
      :sources,
      :known_limits,
      :content_verification
    ]
    defstruct @enforce_keys
  end

  @doc """
  Returns the checked-in table path and immutable expected identities.

  Supplying this value to `load/1` or as provider options is explicitly opt-in.
  """
  def checked_in_options do
    [
      path:
        Application.app_dir(
          :orbital_astro,
          "priv/environment/campaign_environment_2026-01-01_2026-01-04.json"
        ),
      content_identity: %{"sha256" => @table_sha256},
      expected_provider_id: @provider_id,
      expected_provider_revision: @provider_revision,
      expected_dataset_revision: @dataset_revision,
      expected_body: "earth",
      expected_source_inertial_frame: "icrf",
      expected_provider_inertial_frame: "eci_j2000",
      expected_earth_fixed_frame: @earth_fixed_frame,
      expected_time_scale: "utc",
      expected_interpolation: "linear_sample_bracket"
    ]
  end

  @doc false
  def trusted_configuration(opts) when is_list(opts) do
    with :ok <- validate_keyword(opts),
         :ok <- validate_trusted_option_shape(opts),
         {:ok, dataset} <- dataset_from_opts(opts),
         {:ok, capability} <- configured_capability(dataset: dataset),
         %{} = provenance <- provenance(dataset),
         :ok <- validate_configured_binding(capability, provenance) do
      {:ok,
       %{
         dataset: dataset,
         provider_opts: trusted_runtime_options(dataset, opts),
         capability: capability,
         provenance: provenance
       }}
    else
      {:error, reason} ->
        {:error, reason}

      _invalid ->
        {:error, {:invalid_campaign_environment_configuration, :provenance}}
    end
  end

  def trusted_configuration(_opts),
    do: {:error, {:invalid_campaign_environment_configuration, :options}}

  @doc false
  def reserved_evidence?(value) do
    reserved_evidence_value?(value)
  end

  @doc false
  def validate_product_binding(%{} = product, %{} = capability, %{} = provenance) do
    bindings = [
      {"provider_id", product["provider_id"], capability["id"]},
      {"model", product["model"], "iau_2006_2000a_cio"},
      {"provider_revision", product["provider_revision"], provenance["provider_revision"]},
      {"dataset_revision", product["dataset_revision"], provenance["dataset_revision"]},
      {"dataset_semantic_sha256", product["dataset_semantic_sha256"],
       provenance["dataset_semantic_sha256"]},
      {"content_sha256", product["content_sha256"], provenance["content_sha256"]},
      {"source_table_id", product["source_table_id"], provenance["source_table_id"]},
      {"known_limits", product["known_limits"], provenance["known_limits"]},
      {"provenance", product["provenance"], provenance},
      {"coverage_starts_at_s", product["coverage_starts_at_s"],
       provenance["coverage"]["starts_at_s"]},
      {"coverage_ends_at_s", product["coverage_ends_at_s"], provenance["coverage"]["ends_at_s"]},
      {"coverage_time_scale", product["coverage_time_scale"],
       provenance["coverage"]["time_scale"]},
      {"sample_count", product["sample_count"], provenance["sample_count"]},
      {"frame", product["frame"], provenance["earth_fixed_frame"]},
      {"network_access", product["network_access"], false}
    ]

    case Enum.find(bindings, fn {_field, actual, expected} -> actual != expected end) do
      nil ->
        :ok

      {field, actual, expected} ->
        {:error, {:invalid_campaign_environment_product_binding, field, expected, actual}}
    end
  end

  def validate_product_binding(_product, _capability, _provenance),
    do: {:error, {:invalid_campaign_environment_product_binding, :invalid_container}}

  @impl Orbital.Astro.Environment.Provider
  def capabilities do
    %{
      "id" => @provider_id,
      "schema_contract" => "environment_provider_capability.v1",
      "category" => "combined_campaign_environment",
      "model" => "tabular_geocentric_sun_and_iers_earth_orientation",
      "source" => "verified_campaign_environment_table",
      "validation_level" => "analysis",
      "coverage" => %{
        "starts_at_s" => nil,
        "ends_at_s" => nil,
        "time_scale" => "utc_seconds_since_j2000",
        "coverage_policy" => "verified_table_samples"
      },
      "interpolation" => "linear_sample_bracket",
      "supported_bodies" => ["earth"],
      "supported_frames" => ["eci_j2000", @earth_fixed_frame],
      "supported_time_scales" => ["utc"],
      "network_access" => false,
      "outputs" => [
        "sun_direction",
        "earth_rotation",
        "earth_rotation_angle_rad",
        "earth_rotation_rate_rad_s",
        "polar_motion_x_arcsec",
        "polar_motion_y_arcsec",
        "ut1_utc_s"
      ],
      "parameters" => %{
        "input_mode" => "sha256_verified_json_file",
        "provider_revision" => @provider_revision,
        "file_input_integrity" => InputIntegrity.capabilities()
      },
      "known_limits" => @known_limits
    }
  end

  @doc """
  Loads and validates one verified table into an immutable dataset value.
  """
  def load(opts \\ [])

  def load(opts) when is_list(opts) do
    path = Keyword.get(opts, :path)
    content_identity = Keyword.get(opts, :content_identity)

    with :ok <- validate_keyword(opts),
         {:ok, %{bytes: bytes, evidence: evidence}} <-
           InputIntegrity.verify_file(path, content_identity,
             consumer: "environment.campaign_environment_provider"
           ),
         {:ok, table} <- decode_table(bytes),
         :ok <- validate_table_identity(table, opts),
         :ok <- validate_sources(table["sources"]),
         {:ok, samples} <- normalized_samples(table),
         :ok <- validate_horizons_source_rows(table["sources"], samples),
         :ok <- validate_declared_coverage(table, samples),
         :ok <- validate_known_limits(table["known_limits"]),
         dataset =
           %Dataset{
             table_id: table["table_id"],
             provider_id: table["provider_id"],
             provider_revision: table["provider_revision"],
             dataset_revision: table["dataset_revision"],
             body: table["body"],
             source_inertial_frame: table["source_inertial_frame"],
             provider_inertial_frame: table["provider_inertial_frame"],
             earth_fixed_frame: table["earth_fixed_frame"],
             time_scale: table["time_scale"],
             interpolation: table["interpolation"],
             sample_interval_s: table["sample_interval_s"] * 1.0,
             coverage: table["coverage"],
             samples: samples,
             sources: table["sources"],
             known_limits: table["known_limits"],
             content_verification: evidence
           },
         :ok <- validate_dataset(dataset) do
      {:ok, dataset}
    end
  end

  def load(_opts), do: {:error, {:invalid_option, :campaign_environment}}

  @doc """
  Returns the finite capability record for a loaded or file-configured dataset.
  """
  def configured_capability(opts \\ [])

  def configured_capability(opts) when is_list(opts) do
    with {:ok, dataset} <- dataset_from_opts(opts) do
      {:ok,
       capabilities()
       |> put_in(["coverage", "starts_at_s"], dataset.coverage["starts_at_s"])
       |> put_in(["coverage", "ends_at_s"], dataset.coverage["ends_at_s"])
       |> Map.put("source", dataset.table_id)
       |> Map.put("provenance", provenance(dataset))
       |> Map.put("source_identity", source_identity(dataset))
       |> Map.update!("parameters", fn parameters ->
         Map.merge(parameters, %{
           "sample_count" => length(dataset.samples),
           "sample_interval_s" => dataset.sample_interval_s,
           "dataset_revision" => dataset.dataset_revision,
           "dataset_semantic_sha256" => @dataset_semantic_sha256,
           "source_inertial_frame" => dataset.source_inertial_frame,
           "provider_inertial_frame" => dataset.provider_inertial_frame,
           "earth_fixed_frame" => dataset.earth_fixed_frame
         })
       end)}
    end
  end

  def configured_capability(_opts),
    do: {:error, {:invalid_campaign_environment_dataset, :invalid_container}}

  @doc "Prepare the campaign CIO timeline from the validated, source-bound Bulletin B records."
  def timeline(%Dataset{} = dataset) do
    with :ok <- validate_dataset(dataset) do
      cache_key = {__MODULE__, :earth_orientation}

      case Process.get(cache_key) do
        {^dataset, timeline} ->
          {:ok, timeline}

        _ ->
          with {:ok, s} <- parse_orientation_series(dataset),
               {:ok, timeline} <-
                 Timeline.prepare(
                   s,
                   Epoch.new!(dataset.coverage["starts_at_s"], :utc),
                   Epoch.new!(dataset.coverage["ends_at_s"], :utc)
                 ) do
            Process.put(cache_key, {dataset, timeline})
            {:ok, timeline}
          end
      end
    end
  end

  @doc false
  def prepare_epoch_sampler(%Dataset{} = dataset, mode \\ :state) do
    with {:ok, timeline} <- timeline(dataset) do
      samples =
        Enum.chunk_every(dataset.samples, 2, 1, :discard)
        |> Enum.map(fn [a, b] ->
          velocity =
            Vector3.scale(
              Vector3.subtract(b.sun_position_km, a.sun_position_km),
              1 / (b.seconds_since_j2000 - a.seconds_since_j2000)
            )

          {a, b, velocity}
        end)

      frame = Frame.earth_inertial_j2000()
      rotate = if mode == :position, do: &Timeline.position_at/3, else: &Timeline.rotation_at/3

      {:ok,
       fn
         %Epoch{scale: :utc, seconds: seconds} = epoch when is_integer(seconds) ->
           with {:ok, direction, position, rate, acceleration} <-
                  sampled_sun(samples, Epoch.to_seconds(epoch)),
                {:ok, rotation} <- rotate.(timeline, epoch, frame) do
             {:ok, Tuple.to_list(direction), position, rate, acceleration, rotation}
           end

         %Epoch{scale: :utc} ->
           {:error, {:invalid_option, :seconds_since_j2000}}
       end}
    end
  end

  # Right derivative at interior knots and left derivative at the last node.
  defp sampled_sun([{a, b, v} | rest], t)
       when t >= a.seconds_since_j2000 and
              (t < b.seconds_since_j2000 or (rest == [] and t == b.seconds_since_j2000)) do
    with {:ok, u, p, _} <- interpolated_sun(a, b, t) do
      rate =
        Vector3.scale(
          Vector3.subtract(v, Vector3.scale(u, Vector3.dot(u, v))),
          1 / Vector3.norm(p)
        )

      # The chord has zero Cartesian acceleration. Differentiating its unit
      # direction still gives both a radial and a transverse term.
      acceleration =
        Vector3.add(
          Vector3.scale(u, -Vector3.dot(rate, rate)),
          Vector3.scale(rate, -2 * Vector3.dot(u, v) / Vector3.norm(p))
        )

      {:ok, u, p, rate, acceleration}
    end
  end

  defp sampled_sun([_ | tail], t), do: sampled_sun(tail, t)
  defp sampled_sun([], _), do: {:error, {:outside_coverage, :campaign_environment}}

  @doc "Read the archived EOP records without building a CIP table."
  def orientation_series(%Dataset{} = dataset) do
    with :ok <- validate_dataset(dataset) do
      case Process.get({__MODULE__, :earth_orientation}) do
        {^dataset, timeline} -> {:ok, timeline.source}
        _ -> parse_orientation_series(dataset)
      end
    end
  end

  defp parse_orientation_series(dataset) do
    records = Enum.map_join(dataset.samples, "\n", & &1.iers_source_record) <> "\n"
    iers = Enum.find(dataset.sources, &String.starts_with?(&1["product_id"], "finals2000A"))

    with {:ok, retrieved, _} <- DateTime.from_iso8601(iers["retrieved_at"]),
         {:ok, series} <-
           Series.parse(records,
             column_set: :bulletin_b,
             retrieved_on: DateTime.to_date(retrieved)
           ),
         {:ok, table} <- dataset_descriptor(dataset) do
      descriptor = %{
        series.dataset
        | source: "archived IERS finals2000A records",
          provenance:
            Map.put(series.dataset.provenance, "derived_from", [
              Orbital.Artifact.Dataset.ref(table)
            ])
      }

      {:ok, %{series | dataset: descriptor}}
    end
  end

  def fetch(kind, opts \\ [])

  @impl Orbital.Astro.Environment.Provider
  def fetch(:sun_direction, opts) when is_list(opts) do
    with {:ok, dataset} <- dataset_from_opts(opts),
         {:ok, seconds_since_j2000} <- request_seconds(opts),
         :ok <- validate_request_context(dataset, :sun_direction, opts),
         {:ok, direction, _position, interpolation} <-
           sun_at(dataset.samples, seconds_since_j2000) do
      {:ok,
       common_product(dataset, seconds_since_j2000)
       |> Map.merge(interpolation)
       |> Map.merge(%{
         "model" => "tabular_geocentric_geometric_sun_direction",
         "frame" => dataset.provider_inertial_frame,
         "source_frame" => dataset.source_inertial_frame,
         "sun_direction" => Tuple.to_list(direction)
       })}
    end
  end

  def fetch(:earth_rotation, opts) when is_list(opts) do
    with {:ok, dataset} <- dataset_from_opts(opts),
         {:ok, seconds_since_j2000} <- request_seconds(opts),
         :ok <- validate_request_context(dataset, :earth_rotation, opts),
         {:ok, before, after_sample} <-
           bracketing_samples(dataset.samples, seconds_since_j2000),
         {:ok, timeline} <- timeline(dataset),
         epoch = Epoch.new!(seconds_since_j2000, :utc),
         {:ok, p, quality} <- Timeline.parameters(timeline, epoch),
         {:ok, r} <- Timeline.rotation_at(timeline, epoch, Frame.earth_inertial_j2000()) do
      {:ok,
       Map.merge(common_product(dataset, seconds_since_j2000), %{
         "model" => "iau_2006_2000a_cio",
         "frame" => dataset.earth_fixed_frame,
         "earth_rotation_angle_rad" => Model.era(seconds_since_j2000, p.supplied.ut1_utc_s),
         "earth_rotation_rate_rad_s" => r.rate,
         "polar_motion_applied" => true,
         "polar_motion_x_arcsec" => p.supplied.xp_arcsec,
         "polar_motion_y_arcsec" => p.supplied.yp_arcsec,
         "dx_mas" => p.supplied.dx_mas,
         "dy_mas" => p.supplied.dy_mas,
         "lod_s" => p.supplied.lod_s,
         "effective_lod_s" => quality.rates.effective_lod_s,
         "subdaily" => timeline.source.dataset.provenance["subdaily"],
         "ut1_utc_s" => p.supplied.ut1_utc_s,
         "earth_orientation_interpolation" => Atom.to_string(quality.stencil.ut1),
         "interpolation" => Atom.to_string(quality.stencil.ut1),
         "orientation_before_epoch_s" => before.seconds_since_j2000,
         "orientation_after_epoch_s" => after_sample.seconds_since_j2000,
         "orientation_interpolation_fraction" =>
           if(before == after_sample,
             do: 0.0,
             else: interpolation_fraction(before, after_sample, seconds_since_j2000)
           ),
         "eop_status" =>
           Map.new(quality.status, fn {k, v} -> {Atom.to_string(k), Atom.to_string(v)} end)
       })}
    end
  end

  def fetch(kind, _opts) when kind in [:sun_direction, :earth_rotation],
    do: {:error, {:invalid_campaign_environment_dataset, :invalid_container}}

  def fetch(kind, _opts), do: {:error, {:unsupported_environment_product, kind}}

  @doc """
  Returns the exact provider, revision, coverage, content, and source identity.
  """
  def provenance(%Dataset{} = dataset) do
    case validate_dataset(dataset) do
      :ok -> dataset_provenance(dataset)
      {:error, reason} -> {:error, reason}
    end
  end

  def provenance(_dataset),
    do: {:error, {:invalid_campaign_environment_dataset, :invalid_container}}

  @doc "Describe the exact admitted campaign table and the sources from which it was derived."
  def dataset_descriptor(%Dataset{} = dataset) do
    with :ok <- validate_dataset(dataset) do
      {:ok,
       Orbital.Artifact.Dataset.new!(%{
         "kind" => "campaign.environment_table",
         "sha256" => dataset.content_verification["actual_sha256"],
         "byte_count" => dataset.content_verification["byte_count"],
         "source" => dataset.table_id,
         "version" => dataset.dataset_revision,
         "provenance" => %{
           "derived_from" =>
             Enum.map(
               dataset.sources,
               &Map.take(
                 &1,
                 ~w(authority product_id source_revision source_url response_sha256 extracted_payload_sha256 retrieved_at)
               )
             )
         }
       })}
    end
  end

  defp dataset_provenance(dataset) do
    %{
      "provider_id" => dataset.provider_id,
      "provider_revision" => dataset.provider_revision,
      "dataset_revision" => dataset.dataset_revision,
      "dataset_semantic_sha256" => @dataset_semantic_sha256,
      "source_table_id" => dataset.table_id,
      "content_sha256" => dataset.content_verification["actual_sha256"],
      "coverage" => Map.merge(dataset.coverage, %{"time_scale" => dataset.time_scale}),
      "body" => dataset.body,
      "source_inertial_frame" => dataset.source_inertial_frame,
      "provider_inertial_frame" => dataset.provider_inertial_frame,
      "earth_fixed_frame" => dataset.earth_fixed_frame,
      "interpolation" => dataset.interpolation,
      "sample_count" => length(dataset.samples),
      "sample_interval_s" => dataset.sample_interval_s,
      "network_access" => false,
      "trust_boundary" => "sha256_verified_checked_in_campaign_table",
      "source_products" => dataset.sources,
      "file_content_verification" => dataset.content_verification,
      "known_limits" => dataset.known_limits
    }
  end

  defp source_identity(dataset) do
    %{
      "provider_revision" => dataset.provider_revision,
      "source_revision" => dataset.dataset_revision,
      "content_identity" => %{
        "algorithm" => "sha256",
        "sha256" => dataset.content_verification["actual_sha256"]
      }
    }
  end

  defp dataset_from_opts(opts) do
    try do
      with :ok <- validate_dataset_reuse_opts(opts) do
        case Keyword.get(opts, :dataset) do
          %Dataset{} = dataset ->
            case validate_dataset(dataset) do
              :ok -> {:ok, dataset}
              {:error, reason} -> {:error, reason}
            end

          nil ->
            load(opts)

          _dataset ->
            {:error, {:invalid_campaign_environment_dataset, :invalid_container}}
        end
      end
    rescue
      _exception -> {:error, {:invalid_campaign_environment_dataset, :malformed_container}}
    catch
      _kind, _reason -> {:error, {:invalid_campaign_environment_dataset, :malformed_container}}
    end
  end

  defp validate_dataset_reuse_opts(opts) do
    if proper_list?(opts) and Keyword.keyword?(opts) and
         Enum.uniq(Keyword.keys(opts)) == Keyword.keys(opts) do
      :ok
    else
      {:error, {:invalid_campaign_environment_dataset, :malformed_container}}
    end
  end

  defp proper_list?([]), do: true
  defp proper_list?([_head | tail]), do: proper_list?(tail)
  defp proper_list?(_value), do: false

  defp validate_dataset(%Dataset{} = dataset) do
    # BEAM values are immutable. Match the complete value with exact equality,
    # including file-verification metadata and integer/float distinctions. A new
    # or modified value must pass every original gate. One entry per process
    # bounds retention and avoids a global trust/cache invalidation mechanism.
    # A local function identifies the executing code version, even if new code
    # is loaded while an old validation is in progress. Never invoke the cached
    # function; a new version simply replaces this one bounded admission entry.
    validator = &validate_uncached_dataset/2

    if Process.get(@validated_dataset_key) === {validator, dataset} do
      :ok
    else
      validate_uncached_dataset(dataset, validator)
    end
  end

  defp validate_uncached_dataset(dataset, validator) do
    try do
      with :ok <- validate_dataset_file_verification(dataset.content_verification) do
        actual_sha256 = dataset_semantic_sha256(dataset)

        if actual_sha256 == @dataset_semantic_sha256 do
          Process.put(@validated_dataset_key, {validator, dataset})
          :ok
        else
          {:error,
           {:invalid_campaign_environment_dataset, :semantic_digest_mismatch,
            @dataset_semantic_sha256, actual_sha256}}
        end
      end
    rescue
      _exception -> {:error, {:invalid_campaign_environment_dataset, :malformed_container}}
    catch
      _kind, _reason -> {:error, {:invalid_campaign_environment_dataset, :malformed_container}}
    end
  end

  defp validate_dataset_file_verification(%{} = evidence) do
    expected = %{
      "algorithm" => "sha256",
      "consumer" => "environment.campaign_environment_provider",
      "verification_id" =>
        "file_content_verification:environment.campaign_environment_provider:sha256:" <>
          @table_sha256,
      "status" => "pass",
      "reason" => "content_identity_match",
      "expected_sha256" => @table_sha256,
      "actual_sha256" => @table_sha256,
      "verification_scope" => "exact_file_bytes",
      "verified_before_consumption" => true
    }

    if Map.take(evidence, Map.keys(expected)) == expected and
         is_integer(evidence["byte_count"]) and evidence["byte_count"] > 0 do
      :ok
    else
      {:error, {:invalid_campaign_environment_dataset, :file_verification}}
    end
  end

  defp validate_dataset_file_verification(_evidence),
    do: {:error, {:invalid_campaign_environment_dataset, :file_verification}}

  defp dataset_semantic_sha256(%Dataset{} = dataset) do
    dataset
    |> Map.from_struct()
    |> Map.update!(:content_verification, &Map.delete(&1, "verification_id"))
    |> canonical_term()
    |> :erlang.term_to_binary([:deterministic])
    |> sha256()
  end

  defp canonical_term(%{} = map) do
    {:map,
     map
     |> Enum.map(fn {key, value} -> {canonical_term(key), canonical_term(value)} end)
     |> Enum.sort()}
  end

  defp canonical_term(list) when is_list(list), do: {:list, Enum.map(list, &canonical_term/1)}

  defp canonical_term(tuple) when is_tuple(tuple) do
    {:tuple, tuple |> Tuple.to_list() |> Enum.map(&canonical_term/1)}
  end

  defp canonical_term(value), do: value

  defp validate_keyword(opts) do
    if proper_list?(opts) and Keyword.keyword?(opts),
      do: :ok,
      else: {:error, {:invalid_option, :campaign_environment}}
  end

  defp validate_trusted_option_shape(opts) do
    if Keyword.has_key?(opts, :dataset) do
      allowed_keys = [:dataset, :interpolation, :body, :frame, :time_scale]
      keys = Keyword.keys(opts)

      if keys -- allowed_keys == [] and Enum.uniq(keys) == keys do
        :ok
      else
        {:error, {:invalid_campaign_environment_configuration, :options}}
      end
    else
      expected = Map.new(checked_in_options())

      if Map.new(opts) == expected and length(opts) == map_size(expected) do
        :ok
      else
        {:error, {:invalid_campaign_environment_configuration, :checked_in_options_required}}
      end
    end
  end

  defp trusted_runtime_options(dataset, opts) do
    [dataset: dataset, interpolation: dataset.interpolation]
    |> maybe_copy_option(opts, :body)
    |> maybe_copy_option(opts, :frame)
    |> maybe_copy_option(opts, :time_scale)
  end

  defp maybe_copy_option(runtime_opts, source_opts, key) do
    case Keyword.fetch(source_opts, key) do
      {:ok, value} -> Keyword.put(runtime_opts, key, value)
      :error -> runtime_opts
    end
  end

  defp validate_configured_binding(capability, provenance) do
    source_identity = capability["source_identity"]
    parameters = capability["parameters"]

    bindings = [
      {"provider_id", capability["id"], provenance["provider_id"]},
      {"provider_revision", parameters["provider_revision"], provenance["provider_revision"]},
      {"dataset_revision", parameters["dataset_revision"], provenance["dataset_revision"]},
      {"dataset_semantic_sha256", parameters["dataset_semantic_sha256"],
       provenance["dataset_semantic_sha256"]},
      {"content_sha256", source_identity["content_identity"]["sha256"],
       provenance["content_sha256"]},
      {"source_table_id", capability["source"], provenance["source_table_id"]},
      {"interpolation", capability["interpolation"], provenance["interpolation"]},
      {"known_limits", capability["known_limits"], provenance["known_limits"]},
      {"provenance", capability["provenance"], provenance},
      {"coverage_starts_at_s", capability["coverage"]["starts_at_s"],
       provenance["coverage"]["starts_at_s"]},
      {"coverage_ends_at_s", capability["coverage"]["ends_at_s"],
       provenance["coverage"]["ends_at_s"]},
      {"sample_count", parameters["sample_count"], provenance["sample_count"]}
    ]

    case Enum.find(bindings, fn {_field, actual, expected} -> actual != expected end) do
      nil ->
        :ok

      {field, actual, expected} ->
        {:error, {:invalid_campaign_environment_configuration, field, expected, actual}}
    end
  rescue
    _exception -> {:error, {:invalid_campaign_environment_configuration, :malformed_binding}}
  end

  defp reserved_evidence_value?(%{} = map) do
    Map.has_key?(map, :campaign_environment) or
      Map.has_key?(map, "campaign_environment") or
      Enum.any?(map, fn {key, value} ->
        reserved_evidence_value?(key) or reserved_evidence_value?(value)
      end)
  end

  defp reserved_evidence_value?(list) when is_list(list) do
    list == @known_limits or Enum.any?(list, &reserved_evidence_value?/1)
  rescue
    _exception -> true
  end

  defp reserved_evidence_value?(tuple) when is_tuple(tuple) do
    tuple
    |> Tuple.to_list()
    |> Enum.any?(&reserved_evidence_value?/1)
  end

  defp reserved_evidence_value?(value) do
    value in @known_limits or
      value in [
        @provider_id,
        @table_id,
        @provider_revision,
        @dataset_revision,
        @table_sha256,
        @dataset_semantic_sha256,
        "sha256_verified_checked_in_campaign_table"
      ]
  end

  defp decode_table(bytes) do
    decoders = %{
      # Provenance strings travel with worker reports. Keeping slices of the
      # source file charges its entire size to the receiving binary heap per reference.
      string: &:binary.copy/1,
      object_start: fn _old_acc -> %{} end,
      object_push: fn key, value, object ->
        if Map.has_key?(object, key) do
          throw({:duplicate_campaign_environment_json_key, key})
        else
          Map.put(object, key, value)
        end
      end,
      object_finish: fn object, old_acc -> {object, old_acc} end
    }

    case :json.decode(bytes, :campaign_environment_root, decoders) do
      {%{} = table, :campaign_environment_root, <<>>} ->
        {:ok, table}

      {_value, :campaign_environment_root, <<>>} ->
        {:error, {:invalid_campaign_environment_table, :expected_json_object}}

      {_value, :campaign_environment_root, _trailing_bytes} ->
        {:error, {:invalid_campaign_environment_table, :trailing_json_bytes}}
    end
  rescue
    _error -> {:error, {:invalid_campaign_environment_table, :invalid_json}}
  catch
    {:duplicate_campaign_environment_json_key, key} ->
      {:error, {:invalid_campaign_environment_table, {:duplicate_json_key, key}}}
  end

  defp validate_table_identity(table, opts) do
    required_matches = [
      {"schema_contract", @schema_contract},
      {"provider_id", Keyword.get(opts, :expected_provider_id)},
      {"provider_revision", Keyword.get(opts, :expected_provider_revision)},
      {"dataset_revision", Keyword.get(opts, :expected_dataset_revision)},
      {"body", Keyword.get(opts, :expected_body)},
      {"source_inertial_frame", Keyword.get(opts, :expected_source_inertial_frame)},
      {"provider_inertial_frame", Keyword.get(opts, :expected_provider_inertial_frame)},
      {"earth_fixed_frame", Keyword.get(opts, :expected_earth_fixed_frame)},
      {"time_scale", Keyword.get(opts, :expected_time_scale)},
      {"interpolation", Keyword.get(opts, :expected_interpolation)}
    ]

    with :ok <- validate_required_expectations(required_matches),
         :ok <- validate_matches(table, required_matches),
         :ok <- validate_supported_table_contract(table),
         :ok <- nonempty_string(table["table_id"], :table_id),
         :ok <- positive_number(table["sample_interval_s"], :sample_interval_s),
         :ok <- validate_derivation(table["derivation"]) do
      :ok
    end
  end

  defp validate_supported_table_contract(table) do
    supported = [
      {"table_id", @table_id},
      {"provider_id", @provider_id},
      {"provider_revision", @provider_revision},
      {"dataset_revision", @dataset_revision},
      {"body", "earth"},
      {"source_inertial_frame", "icrf"},
      {"provider_inertial_frame", "eci_j2000"},
      {"earth_fixed_frame", @earth_fixed_frame},
      {"time_scale", "utc"},
      {"interpolation", "linear_sample_bracket"}
    ]

    case Enum.find(supported, fn {field, expected} -> table[field] != expected end) do
      nil -> :ok
      {field, _expected} -> {:error, {:unsupported_campaign_environment_table, field}}
    end
  end

  defp validate_required_expectations(matches) do
    case Enum.find(matches, fn {field, expected} ->
           field != "schema_contract" and is_nil(expected)
         end) do
      nil -> :ok
      {field, _expected} -> {:error, {:missing_campaign_environment_identity, field}}
    end
  end

  defp validate_matches(table, matches) do
    Enum.reduce_while(matches, :ok, fn {field, expected}, :ok ->
      actual = table[field]

      if actual == expected do
        {:cont, :ok}
      else
        {:halt, {:error, {:campaign_environment_identity_mismatch, field, expected, actual}}}
      end
    end)
  end

  defp validate_derivation(%{} = derivation) do
    required = [
      "seconds_since_j2000",
      "sun_direction",
      "frame_mapping",
      "earth_rotation_angle",
      "earth_orientation"
    ]

    if Enum.all?(required, &(is_binary(derivation[&1]) and derivation[&1] != "")) do
      :ok
    else
      {:error, {:invalid_campaign_environment_table, :derivation}}
    end
  end

  defp validate_derivation(_derivation),
    do: {:error, {:invalid_campaign_environment_table, :derivation}}

  defp normalized_samples(%{"samples" => samples, "sample_interval_s" => interval_s})
       when is_list(samples) and length(samples) >= 2 and is_number(interval_s) do
    with {:ok, normalized} <- normalize_sample_rows(samples),
         :ok <- strictly_increasing_samples(normalized),
         :ok <- contiguous_samples(normalized, interval_s * 1.0) do
      {:ok, add_earth_rotation_angles(normalized)}
    end
  end

  defp normalized_samples(_table),
    do: {:error, {:invalid_campaign_environment_table, :samples}}

  defp normalize_sample_rows(samples) do
    samples
    |> Enum.with_index()
    |> Enum.reduce_while({:ok, []}, fn {sample, index}, {:ok, acc} ->
      case normalize_sample(sample) do
        {:ok, normalized} -> {:cont, {:ok, [normalized | acc]}}
        {:error, reason} -> {:halt, {:error, {reason, index}}}
      end
    end)
    |> case do
      {:ok, normalized} -> {:ok, Enum.reverse(normalized)}
      error -> error
    end
  end

  defp normalize_sample(%{} = sample) do
    with {:ok, mjd_utc} <- number_field(sample, "mjd_utc"),
         {:ok, sun_position} <- vector_field(sample, "sun_position_icrf_km"),
         {:ok, polar_motion_x} <- number_field(sample, "polar_motion_x_arcsec"),
         {:ok, polar_motion_y} <- number_field(sample, "polar_motion_y_arcsec"),
         {:ok, ut1_utc_s} <- number_field(sample, "ut1_utc_s"),
         :ok <- nonempty_string(sample["calendar_utc"], :calendar_utc),
         :ok <- nonempty_string(sample["iers_source_record"], :iers_source_record) do
      {:ok,
       %{
         mjd_utc: mjd_utc * 1.0,
         seconds_since_j2000: (mjd_utc - @j2000_mjd_utc) * @seconds_per_day,
         sun_position_km: sun_position,
         polar_motion_x_arcsec: polar_motion_x * 1.0,
         polar_motion_y_arcsec: polar_motion_y * 1.0,
         ut1_utc_s: ut1_utc_s * 1.0,
         calendar_utc: sample["calendar_utc"],
         iers_source_record: sample["iers_source_record"]
       }}
    end
  end

  defp normalize_sample(_sample),
    do: {:error, {:invalid_campaign_environment_table, :sample}}

  defp strictly_increasing_samples(samples) do
    if Enum.chunk_every(samples, 2, 1, :discard)
       |> Enum.all?(fn [before, after_sample] -> after_sample.mjd_utc > before.mjd_utc end) do
      :ok
    else
      {:error, {:invalid_campaign_environment_table, :nonmonotonic_or_duplicate_epochs}}
    end
  end

  defp contiguous_samples(samples, interval_s) do
    tolerance_s = 1.0e-6

    if Enum.chunk_every(samples, 2, 1, :discard)
       |> Enum.all?(fn [before, after_sample] ->
         actual_s = after_sample.seconds_since_j2000 - before.seconds_since_j2000
         abs(actual_s - interval_s) <= tolerance_s
       end) do
      :ok
    else
      {:error, {:invalid_campaign_environment_table, :sample_gap}}
    end
  end

  defp add_earth_rotation_angles(samples) do
    first_turn_floor = samples |> List.first() |> era_turns() |> :math.floor()

    angled =
      Enum.map(samples, fn sample ->
        Map.put(
          sample,
          :earth_rotation_angle_rad,
          @two_pi * (era_turns(sample) - first_turn_floor)
        )
      end)

    Enum.with_index(angled)
    |> Enum.map(fn {sample, index} ->
      {before, after_sample} = rate_bracket(angled, index)

      rate =
        (after_sample.earth_rotation_angle_rad - before.earth_rotation_angle_rad) /
          (after_sample.seconds_since_j2000 - before.seconds_since_j2000)

      Map.put(sample, :earth_rotation_rate_rad_s, rate)
    end)
  end

  defp rate_bracket(samples, 0), do: {Enum.at(samples, 0), Enum.at(samples, 1)}

  defp rate_bracket(samples, index) when index == length(samples) - 1,
    do: {Enum.at(samples, index - 1), Enum.at(samples, index)}

  defp rate_bracket(samples, index),
    do: {Enum.at(samples, index - 1), Enum.at(samples, index + 1)}

  defp era_turns(sample) do
    jd_ut1 = sample.mjd_utc + 2_400_000.5 + sample.ut1_utc_s / @seconds_per_day
    @era_at_j2000_turns + @era_rate_turns_per_ut1_day * (jd_ut1 - 2_451_545.0)
  end

  defp validate_declared_coverage(%{"coverage" => coverage}, samples) when is_map(coverage) do
    expected_start = List.first(samples).seconds_since_j2000
    expected_end = List.last(samples).seconds_since_j2000

    if coverage["starts_at_s"] == expected_start and coverage["ends_at_s"] == expected_end do
      :ok
    else
      {:error, {:invalid_campaign_environment_table, :coverage_mismatch}}
    end
  end

  defp validate_declared_coverage(_table, _samples),
    do: {:error, {:invalid_campaign_environment_table, :coverage}}

  defp validate_sources(sources) when is_list(sources) do
    cond do
      not Enum.all?(sources, &valid_source?/1) ->
        {:error, {:invalid_campaign_environment_table, :sources}}

      source_identities(sources) != @source_identities ->
        {:error, {:invalid_campaign_environment_table, :source_identity_mismatch}}

      true ->
        :ok
    end
  end

  defp validate_sources(_sources),
    do: {:error, {:invalid_campaign_environment_table, :sources}}

  defp valid_source?(%{} = source) do
    Enum.all?(
      ["authority", "product_id", "source_revision", "source_url", "retrieved_at"],
      fn key ->
        is_binary(source[key]) and source[key] != ""
      end
    ) and is_binary(source["response_sha256"]) and
      Regex.match?(@sha256_regex, source["response_sha256"])
  end

  defp valid_source?(_source), do: false

  defp source_identities(sources) do
    Enum.map(
      sources,
      &Map.take(&1, [
        "product_id",
        "source_revision",
        "source_url",
        "response_sha256",
        "extracted_payload_sha256"
      ])
    )
  end

  defp validate_horizons_source_rows(
         [%{"raw_soe_rows" => rows, "extracted_payload_sha256" => declared_sha256} | _sources],
         samples
       )
       when is_list(rows) and is_binary(declared_sha256) do
    actual_sha256 = sha256(Enum.join(rows, "\n") <> "\n")

    cond do
      declared_sha256 != @horizons_extracted_payload_sha256 ->
        {:error, {:invalid_campaign_environment_table, :horizons_payload_identity_mismatch}}

      actual_sha256 != declared_sha256 ->
        {:error, {:invalid_campaign_environment_table, :horizons_payload_digest_mismatch}}

      length(rows) != length(samples) ->
        {:error, {:invalid_campaign_environment_table, :horizons_sample_count_mismatch}}

      true ->
        validate_horizons_sample_rows(rows, samples)
    end
  end

  defp validate_horizons_source_rows(_sources, _samples),
    do: {:error, {:invalid_campaign_environment_table, :horizons_source_rows}}

  defp validate_horizons_sample_rows(rows, samples) do
    rows
    |> Enum.zip(samples)
    |> Enum.with_index()
    |> Enum.reduce_while(:ok, fn {{row, sample}, index}, :ok ->
      case parse_horizons_row(row) do
        {:ok, source_sample} ->
          if horizons_sample_matches?(source_sample, sample) do
            {:cont, :ok}
          else
            {:halt,
             {:error, {:invalid_campaign_environment_table, {:horizons_sample_mismatch, index}}}}
          end

        {:error, reason} ->
          {:halt, {:error, {:invalid_campaign_environment_table, {reason, index}}}}
      end
    end)
  end

  defp parse_horizons_row(row) when is_binary(row) do
    case String.split(row, ",") do
      [jd, calendar, x, y, z, ""] ->
        with {:ok, jd_utc} <- strict_float(String.trim(jd)),
             {:ok, calendar_utc} <- horizons_calendar_utc(String.trim(calendar)),
             {:ok, x_km} <- strict_float(String.trim(x)),
             {:ok, y_km} <- strict_float(String.trim(y)),
             {:ok, z_km} <- strict_float(String.trim(z)) do
          {:ok,
           %{
             mjd_utc: jd_utc - 2_400_000.5,
             calendar_utc: calendar_utc,
             sun_position_km: {x_km, y_km, z_km}
           }}
        end

      _parts ->
        {:error, :invalid_horizons_source_row}
    end
  end

  defp parse_horizons_row(_row), do: {:error, :invalid_horizons_source_row}

  defp horizons_calendar_utc(calendar) do
    case Regex.run(
           ~r/\AA\.D\. (\d{4})-Jan-(\d{2}) (\d{2}):(\d{2}):(\d{2})\.0000\z/,
           calendar
         ) do
      [_match, year, day, hour, minute, second] ->
        {:ok, "#{year}-01-#{day}T#{hour}:#{minute}:#{second}Z"}

      _match ->
        {:error, :invalid_horizons_source_epoch}
    end
  end

  defp strict_float(value) do
    case Float.parse(value) do
      {number, ""} -> {:ok, number}
      _parsed -> {:error, :invalid_horizons_source_number}
    end
  end

  defp horizons_sample_matches?(source_sample, sample) do
    source_sample.mjd_utc == sample.mjd_utc and
      source_sample.calendar_utc == sample.calendar_utc and
      source_sample.sun_position_km == sample.sun_position_km
  end

  defp validate_known_limits(@known_limits), do: :ok

  defp validate_known_limits(_limits),
    do: {:error, {:invalid_campaign_environment_table, :known_limits}}

  defp request_seconds(opts) do
    case Keyword.get(opts, :seconds_since_j2000) do
      value when is_number(value) -> {:ok, value * 1.0}
      _value -> {:error, {:invalid_option, :seconds_since_j2000}}
    end
  end

  defp validate_request_context(dataset, product, opts) do
    expected_frame =
      case product do
        :sun_direction -> dataset.provider_inertial_frame
        :earth_rotation -> dataset.earth_fixed_frame
      end

    checks = [
      {:body, normalize_label(Keyword.get(opts, :body, dataset.body)), dataset.body},
      {:frame, normalize_label(Keyword.get(opts, :frame, expected_frame)), expected_frame},
      {:time_scale, normalize_label(Keyword.get(opts, :time_scale, dataset.time_scale)),
       dataset.time_scale},
      {:interpolation, normalize_label(Keyword.get(opts, :interpolation, dataset.interpolation)),
       dataset.interpolation}
    ]

    case Enum.find(checks, fn {_field, actual, expected} -> actual != expected end) do
      nil ->
        :ok

      {field, actual, expected} ->
        {:error, {:campaign_environment_request_mismatch, field, expected, actual}}
    end
  end

  defp normalize_label(value) when is_atom(value), do: Atom.to_string(value)
  defp normalize_label(value), do: value

  defp bracketing_samples(samples, seconds_since_j2000) do
    cond do
      seconds_since_j2000 < List.first(samples).seconds_since_j2000 or
          seconds_since_j2000 > List.last(samples).seconds_since_j2000 ->
        {:error, {:outside_coverage, :campaign_environment}}

      true ->
        case Enum.find(samples, &(&1.seconds_since_j2000 == seconds_since_j2000)) do
          nil ->
            samples
            |> Enum.chunk_every(2, 1, :discard)
            |> Enum.find(fn [before, after_sample] ->
              before.seconds_since_j2000 < seconds_since_j2000 and
                seconds_since_j2000 < after_sample.seconds_since_j2000
            end)
            |> case do
              [before, after_sample] -> {:ok, before, after_sample}
              _missing -> {:error, {:outside_coverage, :campaign_environment}}
            end

          sample ->
            {:ok, sample, sample}
        end
    end
  end

  # Keep timeline.rs in sync. IlluminationBatchTest checks packed states byte for byte.
  defp sun_at(samples, seconds) do
    with {:ok, before, after_sample} <- bracketing_samples(samples, seconds) do
      interpolated_sun(before, after_sample, seconds)
    end
  end

  defp interpolated_sun(sample, sample, _seconds_since_j2000) do
    with {:ok, direction} <- normalize_vector(sample.sun_position_km) do
      {:ok, direction, sample.sun_position_km,
       %{
         "interpolation" => "source_sample_exact",
         "before_epoch_s" => sample.seconds_since_j2000,
         "after_epoch_s" => sample.seconds_since_j2000,
         "interpolation_fraction" => 0.0
       }}
    end
  end

  defp interpolated_sun(before, after_sample, seconds_since_j2000) do
    fraction = interpolation_fraction(before, after_sample, seconds_since_j2000)

    position =
      before.sun_position_km
      |> Vector3.scale(1.0 - fraction)
      |> Vector3.add(Vector3.scale(after_sample.sun_position_km, fraction))

    with {:ok, direction} <- normalize_vector(position) do
      {:ok, direction, position,
       %{
         "interpolation" => "linear_position_then_normalize",
         "before_epoch_s" => before.seconds_since_j2000,
         "after_epoch_s" => after_sample.seconds_since_j2000,
         "interpolation_fraction" => fraction
       }}
    end
  end

  defp normalize_vector(vector) do
    norm = Vector3.norm(vector)

    if norm > 0.0 do
      {:ok, Vector3.scale(vector, 1.0 / norm)}
    else
      {:error, {:invalid_campaign_environment_table, :zero_sun_position}}
    end
  end

  defp interpolation_fraction(before, after_sample, seconds_since_j2000) do
    (seconds_since_j2000 - before.seconds_since_j2000) /
      (after_sample.seconds_since_j2000 - before.seconds_since_j2000)
  end

  defp common_product(dataset, seconds_since_j2000) do
    %{
      "provider_id" => dataset.provider_id,
      "provider_revision" => dataset.provider_revision,
      "dataset_revision" => dataset.dataset_revision,
      "dataset_semantic_sha256" => @dataset_semantic_sha256,
      "source_table_id" => dataset.table_id,
      "content_sha256" => dataset.content_verification["actual_sha256"],
      "seconds_since_j2000" => seconds_since_j2000,
      "coverage_starts_at_s" => dataset.coverage["starts_at_s"],
      "coverage_ends_at_s" => dataset.coverage["ends_at_s"],
      "coverage_time_scale" => dataset.time_scale,
      "sample_count" => length(dataset.samples),
      "network_access" => false,
      "provenance" => dataset_provenance(dataset),
      "known_limits" => dataset.known_limits
    }
  end

  defp number_field(map, key) do
    case map[key] do
      value when is_number(value) -> {:ok, value}
      _value -> {:error, {:invalid_campaign_environment_table, key}}
    end
  end

  defp vector_field(map, key) do
    case map[key] do
      [x, y, z] when is_number(x) and is_number(y) and is_number(z) ->
        {:ok, {x * 1.0, y * 1.0, z * 1.0}}

      _value ->
        {:error, {:invalid_campaign_environment_table, key}}
    end
  end

  defp nonempty_string(value, _field) when is_binary(value) and value != "", do: :ok
  defp nonempty_string(_value, field), do: {:error, {:invalid_campaign_environment_table, field}}

  defp positive_number(value, _field) when is_number(value) and value > 0, do: :ok
  defp positive_number(_value, field), do: {:error, {:invalid_campaign_environment_table, field}}

  defp sha256(bytes) do
    :crypto.hash(:sha256, bytes)
    |> Base.encode16(case: :lower)
  end
end
