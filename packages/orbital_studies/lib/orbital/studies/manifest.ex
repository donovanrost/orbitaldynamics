defmodule Orbital.Studies.Manifest do
  @moduledoc """
  JSON manifest loader for reproducible study execution.

  The first manifest schema is intentionally narrow. It supports explicit
  Cartesian scenarios, mission-plan timelines, and the deterministic
  `circular_leo` scenario generator used by benchmark/demo studies.
  """

  alias Orbital.Artifact.Encoding
  alias Orbital.Astro.Scenario.Fixture
  alias Orbital.Foundation.Maneuver.ImpulsiveBurn
  alias Orbital.Studies.MissionPlan
  alias Orbital.Studies.ResultSet.Report

  alias Orbital.Foundation.CentralBody
  alias Orbital.Foundation.Epoch
  alias Orbital.Foundation.SurfaceSite
  alias Orbital.Astro.Scenario
  alias Orbital.Resources.ResourceSummary
  alias Orbital.Foundation.Spacecraft
  alias Orbital.Foundation.StateVector
  alias Orbital.Studies.Study
  alias Orbital.Optimization.Search.Grid
  alias Orbital.Optimization.Search.MonteCarlo

  alias Orbital.Studies.Manifest.{
    ActivityInput,
    AtmosphereProviderInput,
    GroundNetworkInput,
    GroundStationCatalogInput,
    GroundTrackCrossingInput,
    InputField,
    Sections,
    TargetCatalogInput,
    ValidationError
  }

  alias Orbital.Astro.Propagators.Registry, as: PropagatorRegistry
  alias Orbital.Astro.Propagators.TwoBodyDrag

  @schema_version 1
  @propagator_opts %{
    "atmosphere_provider" => :atmosphere_provider,
    "max_step_s" => :max_step_s,
    "integration" => :integration,
    "min_step_s" => :min_step_s,
    "adaptive_position_tolerance_km" => :adaptive_position_tolerance_km,
    "adaptive_velocity_tolerance_km_s" => :adaptive_velocity_tolerance_km_s
  }
  @outputs %{
    "trajectories" => :trajectories,
    "access_windows" => :access_windows,
    "eclipses" => :eclipses,
    "target_visibility" => :target_visibility,
    "ground_track_crossings" => :ground_track_crossings
  }
  @json_schema_draft "https://json-schema.org/draft/2020-12/schema"
  @json_schema_contract "study_manifest.v2"
  @lint_schema_contract "study_manifest_lint.v1"
  @semantic_validator "study_manifest.from_map + study_runner.validate_run_inputs"
  @lint_error_codes [
    "file_error",
    "invalid_field",
    "invalid_json",
    "invalid_json_object",
    "invalid_manifest",
    "invalid_output",
    "invalid_run_option",
    "manifest_error",
    "missing_field",
    "missing_run_option",
    "unsupported_central_body",
    "unsupported_option",
    "unsupported_output",
    "unsupported_propagator",
    "unsupported_schema_version"
  ]
  @run_option_keys %{
    "max_concurrency" => :max_concurrency,
    "timeout" => :timeout,
    "task_chunk_size" => :task_chunk_size
  }
  @search_objectives Report.supported_objectives()

  @enforce_keys [:study, :run_opts, :central_body, :ground_stations, :targets, :source]

  defstruct [:study, :run_opts, :central_body, :ground_stations, :targets, :source]

  @type t :: %__MODULE__{
          study: Study.t(),
          run_opts: keyword(),
          central_body: CentralBody.t(),
          ground_stations: [SurfaceSite.t()],
          targets: [SurfaceSite.t()],
          source: map()
        }

  @doc """
  Loads a study manifest from JSON on disk.
  """
  def from_file(path) when is_binary(path) do
    with {:ok, content} <- File.read(path),
         {:ok, source} <- decode_json(content),
         {:ok, manifest} <- build(source, Path.dirname(Path.expand(path))) do
      manifest_metadata = %{
        path: path,
        sha256: Encoding.sha256_hex(content)
      }

      {:ok,
       %{
         manifest
         | run_opts: manifest.run_opts ++ [manifest: manifest_metadata],
           source: Map.put(manifest.source, "manifest_path", path)
       }}
    else
      {:error, %File.Error{} = error} -> {:error, {:file_error, error.reason, path}}
      {:error, reason} -> {:error, reason}
    end
  end

  @doc """
  Decodes a JSON study manifest string.
  """
  def from_json(json) when is_binary(json) do
    with {:ok, source} <- decode_json(json), do: from_map(source)
  end

  @doc """
  Builds a runnable study manifest from a decoded JSON map.
  """
  def from_map(%{} = source), do: build(source, File.cwd!())
  def from_map(_source), do: {:error, {:invalid_manifest, :expected_object}}

  defp build(%{} = source, base) do
    with :ok <- validate_schema_version(source),
         {:ok, policy} <-
           Orbital.Astro.ReferenceData.Policy.parse(Map.get(source, "reference_data_policy", %{})),
         {:ok, lock_opts} <- dataset_options(Map.fetch(source, "datasets")),
         {:ok, eop_opts} <-
           Orbital.Studies.Manifest.EarthOrientationInput.parse(source["earth_orientation"], base),
         {:ok, central_body} <- central_body(source),
         {:ok, propagator} <- propagator(source),
         {:ok, scenarios} <- scenarios(source, central_body, propagator),
         {:ok, eclipse_positions} <-
           Orbital.Studies.Manifest.EclipseEphemeris.parse(
             source["eclipse_ephemeris"],
             base,
             scenarios
           ),
         {:ok, mission_plan_metadata} <- mission_plan_metadata(scenarios),
         {:ok, propagator_opts} <- propagator_opts(source, propagator, base),
         {:ok, outputs} <- outputs(source),
         {:ok, ground_stations} <- GroundStationCatalogInput.parse(source),
         {:ok, targets} <- TargetCatalogInput.parse(source),
         {:ok, ground_track_crossings} <- ground_track_crossings(source),
         {:ok, run_options} <- run_options(source),
         {:ok, metadata} <- metadata(source),
         {:ok, campaign_metadata} <- campaign_metadata(source),
         {:ok, section_metadata} <- Sections.metadata(source),
         {:ok, search_metadata} <- search_metadata(source),
         {:ok, monte_carlo_metadata} <- monte_carlo_metadata(source),
         {:ok, constraints} <- constraints(source),
         {:ok, seed_manifest} <- seed_manifest(source),
         {:ok, study_id} <- required(source, "study_id") do
      metadata =
        metadata
        |> Map.put("manifest_schema_version", @schema_version)
        |> Encoding.maybe_put("campaign", campaign_metadata)
        |> Map.merge(Map.new(section_metadata))
        |> Encoding.maybe_put("search", search_metadata)
        |> Encoding.maybe_put("monte_carlo", monte_carlo_metadata)
        |> Encoding.maybe_put("mission_plans", mission_plan_metadata)
        |> Encoding.maybe_put("constraints", constraints)

      study =
        Study.new!(study_id, scenarios,
          propagator: propagator,
          propagator_opts: propagator_opts,
          outputs: outputs,
          seed_manifest: seed_manifest,
          metadata: metadata
        )

      run_opts =
        [
          central_body: central_body,
          ground_stations: ground_stations,
          targets: targets,
          ground_track_crossings: ground_track_crossings
        ] ++
          if(eclipse_positions == [], do: [], else: [eclipse_positions: eclipse_positions]) ++
          [reference_data_policy: policy.settings] ++ eop_opts ++ lock_opts ++ run_options

      {:ok,
       %__MODULE__{
         study: study,
         run_opts: run_opts,
         central_body: central_body,
         ground_stations: ground_stations,
         targets: targets,
         source: source
       }}
    end
  rescue
    error in ArgumentError -> {:error, {:invalid_manifest, Exception.message(error)}}
  end

  @doc false
  # Inputs for the central schema exporter in orbital_dynamics, which exports the manifest JSON Schema.
  def schema_parameters do
    %{
      schema_version: @schema_version,
      propagators: PropagatorRegistry.names(),
      outputs: Map.keys(@outputs),
      search_objectives: @search_objectives,
      json_schema_draft: @json_schema_draft,
      json_schema_contract: @json_schema_contract,
      semantic_validator: @semantic_validator,
      lint_error_codes: @lint_error_codes
    }
  end

  @doc false
  def supported_inputs, do: lint_report_base()["supported"]

  @doc false
  # The fields every study_manifest_lint.v1 report shares (see
  # Orbital.Studies.Runner.ManifestLint).
  def lint_report_base do
    %{
      "schema_contract" => @lint_schema_contract,
      "schema_version" => @schema_version,
      "schema_id" =>
        "https://orbital-dynamics.local/schemas/#{@lint_schema_contract}.schema.json",
      "manifest_schema_contract" => @json_schema_contract,
      "manifest_schema_id" =>
        "https://orbital-dynamics.local/schemas/#{@json_schema_contract}.schema.json",
      "validation_mode" => "study_manifest_lint",
      "semantic_validator" => @semantic_validator,
      "lint_task" => "mix orbital.study.lint --manifest PATH",
      "schema_export_command" =>
        "mix orbital_dynamics.manifest.schema.export --output schemas/study_manifest.v2.schema.json",
      "supported" => %{
        "lint_error_codes" => @lint_error_codes,
        "outputs" => Enum.sort(Map.keys(@outputs)),
        "propagators" => PropagatorRegistry.names(),
        "search_objectives" => Enum.sort(@search_objectives)
      }
    }
  end

  @doc false
  def lint_error(reason), do: ValidationError.build(reason, @schema_version)

  defp decode_json(json) do
    case :json.decode(json) do
      decoded when is_map(decoded) -> {:ok, decoded}
      _decoded -> {:error, {:invalid_json, :expected_object}}
    end
  rescue
    _error -> {:error, :invalid_json}
  end

  defp validate_schema_version(source) do
    case Map.get(source, "schema_version") do
      @schema_version -> :ok
      nil -> {:error, {:missing_field, "schema_version"}}
      other -> {:error, {:unsupported_schema_version, other}}
    end
  end

  defp central_body(source) do
    case Map.get(source, "central_body", "earth") do
      "earth" -> {:ok, CentralBody.earth()}
      %{} = body -> custom_central_body(body)
      other -> {:error, {:unsupported_central_body, other}}
    end
  end

  defp custom_central_body(body) do
    with {:ok, name} <- required_atom(body, "name"),
         {:ok, mu_km3_s2} <- required_number(body, "mu_km3_s2"),
         {:ok, opts} <- central_body_opts(body) do
      {:ok, CentralBody.new!(name, mu_km3_s2, opts)}
    end
  end

  defp central_body_opts(body) do
    with {:ok, radius} <- optional_number(body, "equatorial_radius_km"),
         {:ok, j2} <- optional_number(body, "j2") do
      {:ok, compact_keyword(equatorial_radius_km: radius, j2: j2)}
    end
  end

  defp scenarios(source, central_body, propagator) do
    with {:ok, scenario_specs} <- optional_list(source, "scenarios"),
         {:ok, explicit_scenarios} <- scenario_specs(scenario_specs, central_body, propagator),
         {:ok, mission_plan_scenarios} <- mission_plan_scenarios(source, central_body),
         {:ok, campaign_scenarios} <- campaign_scenarios(source, central_body),
         {:ok, section_scenarios} <- Sections.scenarios(source, central_body),
         {:ok, search_scenarios} <- search_scenarios(source, central_body),
         {:ok, monte_carlo_scenarios} <- monte_carlo_scenarios(source, central_body),
         scenarios =
           explicit_scenarios ++
             mission_plan_scenarios ++
             campaign_scenarios ++
             section_scenarios ++ search_scenarios ++ monte_carlo_scenarios,
         :ok <- validate_non_empty_scenarios(scenarios) do
      {:ok, scenarios}
    end
  end

  defp scenario_specs(scenario_specs, central_body, propagator) do
    scenario_specs
    |> Enum.reduce_while({:ok, []}, fn scenario_spec, {:ok, scenarios} ->
      case explicit_scenario(scenario_spec, central_body, propagator) do
        {:ok, built} -> {:cont, {:ok, scenarios ++ built}}
        {:error, reason} -> {:halt, {:error, reason}}
      end
    end)
  end

  defp explicit_scenario(%{"tle" => text} = spec, body, propagator) do
    cond do
      Map.has_key?(spec, "initial_state") or Map.has_key?(spec, "generator") ->
        {:error, {:ambiguous_field, "tle"}}

      !is_binary(text) or !Code.ensure_loaded?(propagator) or
          !function_exported?(propagator, :scenario_from_tle, 4) ->
        {:error, {:unsupported_field, "tle"}}

      true ->
        with {:ok, id} <- required(spec, "id"),
             {:ok, craft} <- spacecraft(spec),
             {:ok, duration} <- required_number(spec, "duration_s"),
             {:ok, step} <- required_number(spec, "output_step_s"),
             {:ok, burns} <- maneuvers(spec),
             {:ok, built} <-
               propagator.scenario_from_tle(id, craft, text,
                 central_body: body,
                 duration_s: duration,
                 output_step_s: step,
                 maneuvers: burns
               ) do
          {:ok, [built]}
        end
    end
  end

  defp explicit_scenario(spec, body, _propagator), do: scenario(spec, body)

  defp validate_non_empty_scenarios([]), do: {:error, {:missing_field, "scenarios"}}
  defp validate_non_empty_scenarios(_scenarios), do: :ok

  defp mission_plan_metadata(scenarios) do
    scenarios
    |> Enum.map(&get_in(&1.metadata, [:mission_plan]))
    |> Enum.reject(&is_nil/1)
    |> case do
      [] -> {:ok, nil}
      plans -> {:ok, plans}
    end
  end

  defp scenario(%{"generator" => "circular_leo"} = spec, central_body) do
    with :ok <- reject_generated_maneuvers(spec),
         {:ok, opts} <- circular_leo_opts(spec, central_body) do
      {:ok, Fixture.circular_leo(opts)}
    end
  end

  defp scenario(%{} = spec, central_body) do
    with {:ok, id} <- required(spec, "id"),
         {:ok, spacecraft} <- spacecraft(spec),
         {:ok, initial_state} <- initial_state(spec),
         {:ok, duration_s} <- required_number(spec, "duration_s"),
         {:ok, output_step_s} <- required_number(spec, "output_step_s"),
         {:ok, maneuvers} <- maneuvers(spec) do
      {:ok,
       [
         Scenario.new!(id, spacecraft, initial_state,
           duration_s: duration_s,
           output_step_s: output_step_s,
           central_body: central_body,
           maneuvers: maneuvers
         )
       ]}
    end
  end

  defp scenario(_spec, _central_body), do: {:error, {:invalid_field, "scenarios"}}

  defp mission_plan_scenarios(%{"mission_plans" => plans}, central_body) when is_list(plans) do
    plans
    |> Enum.reduce_while({:ok, []}, fn plan_spec, {:ok, scenarios} ->
      case mission_plan_scenario(plan_spec, central_body) do
        {:ok, scenario} -> {:cont, {:ok, scenarios ++ [scenario]}}
        {:error, reason} -> {:halt, {:error, reason}}
      end
    end)
  end

  defp mission_plan_scenarios(%{"mission_plans" => _plans}, _central_body),
    do: {:error, {:invalid_field, "mission_plans"}}

  defp mission_plan_scenarios(_source, _central_body), do: {:ok, []}

  defp mission_plan_scenario(%{} = spec, central_body) do
    with {:ok, id} <- required(spec, "id"),
         {:ok, spacecraft} <- spacecraft(spec),
         {:ok, initial_state} <- initial_state(spec),
         {:ok, horizon_s} <- required_number(spec, "horizon_s"),
         {:ok, output_step_s} <- required_number(spec, "output_step_s"),
         {:ok, activities} <- activities(spec),
         {:ok, activities} <- scoped_activities(activities, id, spacecraft.id),
         {:ok, metadata} <- metadata(spec) do
      plan =
        MissionPlan.new!(id, spacecraft, initial_state,
          horizon_s: horizon_s,
          output_step_s: output_step_s,
          central_body: central_body,
          activities: activities,
          metadata: metadata
        )

      MissionPlan.to_scenario(plan)
    end
  end

  defp mission_plan_scenario(_spec, _central_body),
    do: {:error, {:invalid_field, "mission_plans"}}

  defp campaign_scenarios(%{"campaign" => %{} = campaign}, central_body) do
    with {:ok, horizon} <- required_map(campaign, "planning_horizon"),
         {:ok, duration_s} <- required_number(horizon, "duration_s"),
         {:ok, output_step_s} <- required_number(horizon, "output_step_s"),
         {:ok, spacecraft_specs} <- required_list(campaign, "spacecraft") do
      spacecraft_specs
      |> Enum.reduce_while({:ok, []}, fn spacecraft_spec, {:ok, scenarios} ->
        case campaign_spacecraft_scenario(
               spacecraft_spec,
               duration_s,
               output_step_s,
               central_body
             ) do
          {:ok, scenario} -> {:cont, {:ok, scenarios ++ [scenario]}}
          {:error, reason} -> {:halt, {:error, reason}}
        end
      end)
    end
  end

  defp campaign_scenarios(%{"campaign" => _campaign}, _central_body),
    do: {:error, {:invalid_field, "campaign"}}

  defp campaign_scenarios(_source, _central_body), do: {:ok, []}

  defp campaign_spacecraft_scenario(%{} = spec, duration_s, output_step_s, central_body) do
    with {:ok, id} <- required(spec, "id"),
         {:ok, spacecraft} <- campaign_spacecraft(spec),
         {:ok, initial_state} <- initial_state(spec) do
      {:ok,
       Scenario.new!(id, spacecraft, initial_state,
         duration_s: duration_s,
         output_step_s: output_step_s,
         central_body: central_body,
         metadata: %{campaign_spacecraft_id: id}
       )}
    end
  end

  defp campaign_spacecraft_scenario(_spec, _duration_s, _output_step_s, _central_body),
    do: {:error, {:invalid_field, "campaign.spacecraft"}}

  defp search_scenarios(%{"search" => %{} = search}, central_body) do
    case Map.get(search, "generator", "impulsive_burn_grid") do
      "impulsive_burn_grid" -> impulsive_burn_grid(search, central_body)
      other -> {:error, {:unsupported_search_generator, other}}
    end
  end

  defp search_scenarios(%{"search" => _search}, _central_body),
    do: {:error, {:invalid_field, "search"}}

  defp search_scenarios(_source, _central_body), do: {:ok, []}

  defp monte_carlo_scenarios(%{"monte_carlo" => %{} = monte_carlo}, central_body) do
    case Map.get(monte_carlo, "generator", "state_vector_dispersion") do
      "state_vector_dispersion" -> state_vector_dispersion(monte_carlo, central_body)
      other -> {:error, {:unsupported_monte_carlo_generator, other}}
    end
  end

  defp monte_carlo_scenarios(%{"monte_carlo" => _monte_carlo}, _central_body),
    do: {:error, {:invalid_field, "monte_carlo"}}

  defp monte_carlo_scenarios(_source, _central_body), do: {:ok, []}

  defp impulsive_burn_grid(search, central_body) do
    with {:ok, base_scenario_spec} <- required_map(search, "base_scenario"),
         {:ok, [base_scenario]} <- scenario(base_scenario_spec, central_body),
         {:ok, burn_epoch_s_values} <- required_number_list(search, "burn_epoch_s"),
         {:ok, delta_v_values} <- required_vector_list(search, "delta_v_km_s"),
         {:ok, id_prefix} <- optional_string(search, "id_prefix", "#{base_scenario.id}_grid") do
      {:ok,
       Grid.impulsive_burn_grid(base_scenario,
         burn_epoch_s: burn_epoch_s_values,
         delta_v_km_s: delta_v_values,
         id_prefix: id_prefix
       )}
    else
      {:ok, _other} -> {:error, {:invalid_field, "search.base_scenario"}}
      {:error, reason} -> {:error, reason}
    end
  rescue
    error in ArgumentError -> {:error, {:invalid_search, Exception.message(error)}}
  end

  defp state_vector_dispersion(monte_carlo, central_body) do
    with {:ok, base_scenario_spec} <- required_map(monte_carlo, "base_scenario"),
         {:ok, [base_scenario]} <- scenario(base_scenario_spec, central_body),
         {:ok, count} <- required_positive_integer(monte_carlo, "count"),
         {:ok, seed} <- required_non_negative_integer(monte_carlo, "seed"),
         {:ok, position_sigma_km} <- required_vector(monte_carlo, "position_sigma_km"),
         {:ok, velocity_sigma_km_s} <- required_vector(monte_carlo, "velocity_sigma_km_s"),
         :ok <- validate_non_negative_vector(position_sigma_km, "position_sigma_km"),
         :ok <- validate_non_negative_vector(velocity_sigma_km_s, "velocity_sigma_km_s"),
         {:ok, id_prefix} <- optional_string(monte_carlo, "id_prefix", "#{base_scenario.id}_mc") do
      {:ok,
       MonteCarlo.state_vector_dispersion(base_scenario,
         count: count,
         seed: seed,
         position_sigma_km: position_sigma_km,
         velocity_sigma_km_s: velocity_sigma_km_s,
         id_prefix: id_prefix
       )}
    else
      {:ok, _other} -> {:error, {:invalid_field, "monte_carlo.base_scenario"}}
      {:error, reason} -> {:error, reason}
    end
  rescue
    error in ArgumentError -> {:error, {:invalid_monte_carlo, Exception.message(error)}}
  end

  defp search_metadata(%{"search" => %{} = search}) do
    with {:ok, generator} <- search_generator(search),
         {:ok, burn_epoch_s_values} <- required_number_list(search, "burn_epoch_s"),
         {:ok, delta_v_values} <- required_vector_list(search, "delta_v_km_s"),
         {:ok, id_prefix} <- optional_string(search, "id_prefix"),
         {:ok, objective} <- optional_search_objective(search),
         {:ok, objective_direction} <- optional_search_objective_direction(search, objective),
         {:ok, rank_limit} <- optional_search_rank_limit(search, objective) do
      {:ok,
       %{
         "generator" => generator,
         "burn_epoch_s" => burn_epoch_s_values,
         "delta_v_km_s" => delta_v_values
       }
       |> Encoding.maybe_put("id_prefix", id_prefix)
       |> Encoding.maybe_put("objective", objective)
       |> Encoding.maybe_put("objective_direction", objective_direction)
       |> Encoding.maybe_put("rank_limit", rank_limit)}
    end
  end

  defp search_metadata(%{"search" => _search}), do: {:error, {:invalid_field, "search"}}
  defp search_metadata(_source), do: {:ok, nil}

  defp monte_carlo_metadata(%{"monte_carlo" => %{} = monte_carlo}) do
    with {:ok, generator} <- monte_carlo_generator(monte_carlo),
         {:ok, count} <- required_positive_integer(monte_carlo, "count"),
         {:ok, seed} <- required_non_negative_integer(monte_carlo, "seed"),
         {:ok, position_sigma_km} <- required_vector(monte_carlo, "position_sigma_km"),
         {:ok, velocity_sigma_km_s} <- required_vector(monte_carlo, "velocity_sigma_km_s"),
         :ok <- validate_non_negative_vector(position_sigma_km, "position_sigma_km"),
         :ok <- validate_non_negative_vector(velocity_sigma_km_s, "velocity_sigma_km_s"),
         {:ok, id_prefix} <- optional_string(monte_carlo, "id_prefix"),
         {:ok, objective} <- optional_objective(monte_carlo, "monte_carlo.objective"),
         {:ok, objective_direction} <-
           optional_objective_direction(
             monte_carlo,
             objective,
             "monte_carlo.objective_direction"
           ),
         {:ok, rank_limit} <-
           optional_rank_limit(monte_carlo, objective, "monte_carlo.rank_limit") do
      {:ok,
       %{
         "generator" => generator,
         "count" => count,
         "seed" => seed,
         "position_sigma_km" => Tuple.to_list(position_sigma_km),
         "velocity_sigma_km_s" => Tuple.to_list(velocity_sigma_km_s)
       }
       |> Encoding.maybe_put("id_prefix", id_prefix)
       |> Encoding.maybe_put("objective", objective)
       |> Encoding.maybe_put("objective_direction", objective_direction)
       |> Encoding.maybe_put("rank_limit", rank_limit)}
    end
  end

  defp monte_carlo_metadata(%{"monte_carlo" => _monte_carlo}),
    do: {:error, {:invalid_field, "monte_carlo"}}

  defp monte_carlo_metadata(_source), do: {:ok, nil}

  defp campaign_metadata(%{"campaign" => %{} = campaign}) do
    with {:ok, horizon} <- required_map(campaign, "planning_horizon"),
         {:ok, duration_s} <- required_number(horizon, "duration_s"),
         {:ok, output_step_s} <- required_number(horizon, "output_step_s"),
         {:ok, spacecraft_specs} <- required_list(campaign, "spacecraft"),
         {:ok, target_specs} <- required_list(campaign, "targets"),
         {:ok, constraints} <- campaign_constraints(campaign),
         {:ok, scoring_policy} <- campaign_scoring_policy(campaign),
         {:ok, ground_network} <- campaign_ground_network(campaign),
         {:ok, resource_summaries} <- campaign_resource_summaries(campaign) do
      {:ok,
       %{
         "planning_horizon" => %{
           "duration_s" => duration_s * 1.0,
           "output_step_s" => output_step_s * 1.0
         },
         "spacecraft" => Enum.map(spacecraft_specs, &campaign_spacecraft_metadata/1),
         "targets" => Enum.map(target_specs, &target_metadata/1),
         "constraints" => constraints,
         "scoring_policy" => scoring_policy,
         "ground_network" => ground_network,
         "resource_summaries" => resource_summaries
       }}
    end
  rescue
    error in ArgumentError -> {:error, {:invalid_campaign, Exception.message(error)}}
  end

  defp campaign_metadata(%{"campaign" => _campaign}), do: {:error, {:invalid_field, "campaign"}}
  defp campaign_metadata(_source), do: {:ok, nil}

  defp campaign_ground_network(campaign), do: GroundNetworkInput.campaign(campaign)

  defp campaign_resource_summaries(campaign) do
    with {:ok, summaries} <- optional_list(campaign, "resource_summaries") do
      {:ok, ResourceSummary.to_maps(summaries)}
    end
  rescue
    error in ArgumentError ->
      {:error, {:invalid_campaign, Exception.message(error)}}
  end

  defp campaign_spacecraft_metadata(%{} = spec) do
    %{
      "id" => Map.get(spec, "id"),
      "dry_mass_kg" => Map.get(spec, "dry_mass_kg"),
      "propellant_mass_kg" => Map.get(spec, "propellant_mass_kg"),
      "area_m2" => Map.get(spec, "area_m2"),
      "solar_radiation_pressure_area_m2" => spec["solar_radiation_pressure_area_m2"],
      "solar_radiation_pressure_coefficient" => spec["solar_radiation_pressure_coefficient"],
      "drag_coefficient" => Map.get(spec, "drag_coefficient")
    }
    |> Enum.reject(fn {_key, value} -> is_nil(value) end)
    |> Map.new()
  end

  defp campaign_constraints(campaign) do
    case Map.get(campaign, "constraints", %{}) do
      %{} = constraints ->
        with {:ok, min_activity_duration_s} <-
               optional_number(constraints, "min_activity_duration_s"),
             {:ok, max_timeline_activities} <-
               optional_positive_integer(constraints, "max_timeline_activities", nil),
             {:ok, avoid_eclipse?} <- optional_boolean(constraints, "avoid_eclipse", true) do
          {:ok,
           %{}
           |> Encoding.maybe_put("min_activity_duration_s", min_activity_duration_s || 0.0)
           |> Encoding.maybe_put("max_timeline_activities", max_timeline_activities)
           |> Map.put("avoid_eclipse", avoid_eclipse?)}
        end

      _constraints ->
        {:error, {:invalid_field, "campaign.constraints"}}
    end
  end

  defp campaign_scoring_policy(campaign) do
    case Map.get(campaign, "scoring_policy", %{}) do
      %{} = policy ->
        with {:ok, target_value_weight} <- optional_number(policy, "target_value_weight"),
             {:ok, contact_value_weight} <- optional_number(policy, "contact_value_weight"),
             {:ok, eclipse_penalty_weight} <- optional_number(policy, "eclipse_penalty_weight"),
             {:ok, activity_count_penalty} <- optional_number(policy, "activity_count_penalty"),
             {:ok, rank_limit} <- optional_positive_integer(policy, "rank_limit", 10) do
          {:ok,
           %{
             "target_value_weight" => target_value_weight || 1.0,
             "contact_value_weight" => contact_value_weight || 0.1,
             "eclipse_penalty_weight" => eclipse_penalty_weight || 1.0,
             "activity_count_penalty" => activity_count_penalty || 0.0,
             "rank_limit" => rank_limit
           }}
        end

      _policy ->
        {:error, {:invalid_field, "campaign.scoring_policy"}}
    end
  end

  defp monte_carlo_generator(monte_carlo) do
    case Map.get(monte_carlo, "generator", "state_vector_dispersion") do
      "state_vector_dispersion" -> {:ok, "state_vector_dispersion"}
      other -> {:error, {:unsupported_monte_carlo_generator, other}}
    end
  end

  defp search_generator(search) do
    case Map.get(search, "generator", "impulsive_burn_grid") do
      "impulsive_burn_grid" -> {:ok, "impulsive_burn_grid"}
      other -> {:error, {:unsupported_search_generator, other}}
    end
  end

  defp optional_search_objective(search) do
    optional_objective(search, "search.objective")
  end

  defp optional_search_objective_direction(search, nil) do
    optional_objective_direction(search, nil, "search.objective_direction")
  end

  defp optional_search_objective_direction(search, objective) do
    optional_objective_direction(search, objective, "search.objective_direction")
  end

  defp optional_search_rank_limit(search, nil) do
    optional_rank_limit(search, nil, "search.rank_limit")
  end

  defp optional_search_rank_limit(search, objective) do
    optional_rank_limit(search, objective, "search.rank_limit")
  end

  defp optional_objective(map, field) do
    case Map.fetch(map, "objective") do
      {:ok, objective} when objective in @search_objectives -> {:ok, objective}
      {:ok, _objective} -> {:error, {:invalid_field, field}}
      :error -> {:ok, nil}
    end
  end

  defp optional_objective_direction(map, nil, field) do
    case Map.fetch(map, "objective_direction") do
      {:ok, _direction} -> {:error, {:invalid_field, field}}
      :error -> {:ok, nil}
    end
  end

  defp optional_objective_direction(map, objective, field) do
    inferred_direction = Report.objective_direction_label(objective)

    case Map.fetch(map, "objective_direction") do
      {:ok, ^inferred_direction} ->
        {:ok, inferred_direction}

      {:ok, direction} when direction in ["maximize", "minimize"] ->
        {:error, {:invalid_objective_direction, objective, direction, inferred_direction}}

      {:ok, _direction} ->
        {:error, {:invalid_field, field}}

      :error ->
        {:ok, inferred_direction}
    end
  end

  defp optional_rank_limit(map, nil, field) do
    case Map.fetch(map, "rank_limit") do
      {:ok, _limit} -> {:error, {:invalid_field, field}}
      :error -> {:ok, nil}
    end
  end

  defp optional_rank_limit(map, _objective, _field) do
    optional_positive_integer(map, "rank_limit", 10)
  end

  defp constraints(source) do
    with {:ok, specs} <- optional_list(source, "constraints") do
      specs
      |> Enum.reduce_while({:ok, []}, fn spec, {:ok, constraints} ->
        case constraint(spec) do
          {:ok, constraint} -> {:cont, {:ok, constraints ++ [constraint]}}
          {:error, reason} -> {:halt, {:error, reason}}
        end
      end)
      |> case do
        {:ok, []} -> {:ok, nil}
        result -> result
      end
    end
  end

  defp constraint(%{} = spec) do
    with {:ok, id} <- required(spec, "id"),
         {:ok, metric} <- required_constraint_metric(spec),
         {:ok, operator} <- required_constraint_operator(spec),
         {:ok, value} <- required_number(spec, "value") do
      {:ok,
       %{
         "id" => id,
         "metric" => metric,
         "operator" => operator,
         "value" => value * 1.0
       }}
    end
  end

  defp constraint(_spec), do: {:error, {:invalid_field, "constraints"}}

  defp required_constraint_metric(spec) do
    case Map.fetch(spec, "metric") do
      {:ok, metric} when metric in @search_objectives -> {:ok, metric}
      {:ok, _metric} -> {:error, {:invalid_field, "constraints.metric"}}
      :error -> {:error, {:missing_field, "constraints.metric"}}
    end
  end

  defp required_constraint_operator(spec) do
    case Map.fetch(spec, "operator") do
      {:ok, operator} when operator in ["<", "<=", "==", ">=", ">"] -> {:ok, operator}
      {:ok, _operator} -> {:error, {:invalid_field, "constraints.operator"}}
      :error -> {:error, {:missing_field, "constraints.operator"}}
    end
  end

  defp reject_generated_maneuvers(%{"maneuvers" => _maneuvers}),
    do: {:error, {:unsupported_field, "scenarios.maneuvers_for_generator"}}

  defp reject_generated_maneuvers(_spec), do: :ok

  defp circular_leo_opts(spec, central_body) do
    with {:ok, count} <- required_positive_integer(spec, "count"),
         {:ok, duration_s} <- required_number(spec, "duration_s"),
         {:ok, output_step_s} <- required_number(spec, "output_step_s"),
         {:ok, phase} <- optional_number(spec, "initial_phase_rad"),
         {:ok, radius_km} <- optional_number(spec, "radius_km"),
         {:ok, dry_mass_kg} <- optional_number(spec, "dry_mass_kg"),
         {:ok, propellant_mass_kg} <- optional_number(spec, "propellant_mass_kg"),
         {:ok, area_m2} <- optional_number(spec, "area_m2"),
         {:ok, srp_area} <- optional_number(spec, "solar_radiation_pressure_area_m2"),
         {:ok, cr} <- optional_number(spec, "solar_radiation_pressure_coefficient"),
         {:ok, drag_coefficient} <- optional_number(spec, "drag_coefficient"),
         {:ok, id_prefix} <- optional_string(spec, "id_prefix", "manifest_leo"),
         {:ok, epoch} <- optional_epoch(spec),
         {:ok, frame} <- optional_frame(spec) do
      {:ok,
       compact_keyword(
         count: count,
         duration_s: duration_s,
         output_step_s: output_step_s,
         initial_phase_rad: phase,
         radius_km: radius_km,
         dry_mass_kg: dry_mass_kg,
         propellant_mass_kg: propellant_mass_kg,
         area_m2: area_m2,
         solar_radiation_pressure_area_m2: srp_area,
         solar_radiation_pressure_coefficient: cr,
         drag_coefficient: drag_coefficient,
         id_prefix: id_prefix,
         epoch: epoch,
         frame: frame,
         central_body: central_body
       )}
    end
  end

  defp spacecraft(spec) do
    with {:ok, spacecraft} <- required_map(spec, "spacecraft"),
         {:ok, id} <- required(spacecraft, "id"),
         {:ok, dry_mass_kg} <- required_number(spacecraft, "dry_mass_kg"),
         {:ok, propellant_mass_kg} <- optional_number(spacecraft, "propellant_mass_kg"),
         {:ok, area_m2} <- optional_number(spacecraft, "area_m2"),
         {:ok, srp_area} <- optional_number(spacecraft, "solar_radiation_pressure_area_m2"),
         {:ok, cr} <- optional_number(spacecraft, "solar_radiation_pressure_coefficient"),
         {:ok, drag_coefficient} <- optional_number(spacecraft, "drag_coefficient") do
      {:ok,
       Spacecraft.new!(
         id,
         dry_mass_kg,
         compact_keyword(
           propellant_mass_kg: propellant_mass_kg,
           area_m2: area_m2,
           solar_radiation_pressure_area_m2: srp_area,
           solar_radiation_pressure_coefficient: cr,
           drag_coefficient: drag_coefficient
         )
       )}
    end
  end

  defp campaign_spacecraft(spec) do
    with {:ok, id} <- required(spec, "id"),
         {:ok, dry_mass_kg} <- required_number(spec, "dry_mass_kg"),
         {:ok, propellant_mass_kg} <- optional_number(spec, "propellant_mass_kg"),
         {:ok, area_m2} <- optional_number(spec, "area_m2"),
         {:ok, srp_area} <- optional_number(spec, "solar_radiation_pressure_area_m2"),
         {:ok, cr} <- optional_number(spec, "solar_radiation_pressure_coefficient"),
         {:ok, drag_coefficient} <- optional_number(spec, "drag_coefficient") do
      {:ok,
       Spacecraft.new!(
         id,
         dry_mass_kg,
         compact_keyword(
           propellant_mass_kg: propellant_mass_kg,
           area_m2: area_m2,
           solar_radiation_pressure_area_m2: srp_area,
           solar_radiation_pressure_coefficient: cr,
           drag_coefficient: drag_coefficient
         )
       )}
    end
  end

  defp initial_state(spec) do
    with {:ok, initial_state} <- required_map(spec, "initial_state"),
         {:ok, position_km} <- required_vector(initial_state, "position_km"),
         {:ok, velocity_km_s} <- required_vector(initial_state, "velocity_km_s"),
         {:ok, epoch} <- epoch(initial_state),
         {:ok, frame} <- frame(initial_state) do
      {:ok, StateVector.new!(position_km, velocity_km_s, epoch, frame)}
    end
  end

  defp maneuvers(spec) do
    spec
    |> Map.get("maneuvers", [])
    |> case do
      maneuvers when is_list(maneuvers) ->
        maneuvers
        |> Enum.reduce_while({:ok, []}, fn maneuver_spec, {:ok, maneuvers} ->
          case maneuver(maneuver_spec) do
            {:ok, maneuver} -> {:cont, {:ok, maneuvers ++ [maneuver]}}
            {:error, reason} -> {:halt, {:error, reason}}
          end
        end)

      _other ->
        {:error, {:invalid_field, "maneuvers"}}
    end
  end

  defp maneuver(%{} = spec) do
    with {:ok, id} <- required(spec, "id"),
         {:ok, epoch} <- epoch(spec),
         {:ok, delta_v_km_s} <- required_vector(spec, "delta_v_km_s"),
         {:ok, frame} <- frame(spec) do
      {:ok, ImpulsiveBurn.new!(id, epoch, delta_v_km_s, frame)}
    end
  end

  defp maneuver(_spec), do: {:error, {:invalid_field, "maneuvers"}}

  defp activities(spec), do: ActivityInput.activities(spec)

  defp scoped_activities(activities, scenario_id, spacecraft_id),
    do: ActivityInput.scoped_activities(activities, scenario_id, spacecraft_id)

  defp epoch(source) do
    with {:ok, epoch} <- required_map(source, "epoch"),
         {:ok, seconds_since_j2000} <- required_number(epoch, "seconds_since_j2000"),
         {:ok, scale} <- InputField.scenario_time_scale(epoch) do
      {:ok, Epoch.new!(seconds_since_j2000, scale)}
    end
  end

  defp optional_epoch(source) do
    case Map.fetch(source, "epoch") do
      {:ok, _epoch} -> epoch(source)
      :error -> {:ok, nil}
    end
  end

  defp frame(source), do: InputField.frame(source)

  defp optional_frame(source) do
    case Map.fetch(source, "frame") do
      {:ok, _frame} -> frame(source)
      :error -> {:ok, nil}
    end
  end

  defp propagator(source) do
    case Map.get(source, "propagator", "two_body") do
      key when is_binary(key) ->
        case PropagatorRegistry.fetch(key) do
          {:ok, module} -> {:ok, module}
          :error -> {:error, {:unsupported_propagator, key}}
        end

      other ->
        {:error, {:unsupported_propagator, other}}
    end
  end

  defp propagator_opts(source, propagator, base) do
    with {:ok, opts} <-
           source
           |> Map.get("propagator_opts", %{})
           |> known_keyword_map("propagator_opts", @propagator_opts) do
      normalize_propagator_opts(propagator, opts, base)
    end
  end

  defp normalize_propagator_opts(Orbital.Astro.Propagators.J2Drag, opts, base) do
    case opts[:atmosphere_provider] do
      %{"provider" => "nrlmsise00"} -> normalize_propagator_opts(TwoBodyDrag, opts, base)
      _ -> normalize_propagator_opts(:generic, opts, base)
    end
  end

  defp normalize_propagator_opts(propagator, opts, base) when propagator == TwoBodyDrag do
    case Keyword.keys(opts) -- [:max_step_s, :atmosphere_provider] do
      [] ->
        with {:ok, atmosphere_provider} <-
               AtmosphereProviderInput.parse(Keyword.get(opts, :atmosphere_provider), base) do
          {:ok, maybe_keyword_replace(opts, :atmosphere_provider, atmosphere_provider)}
        end

      [unsupported | _rest] ->
        {:error, {:unsupported_option, "propagator_opts", Atom.to_string(unsupported)}}
    end
  end

  defp normalize_propagator_opts(_propagator, opts, _) do
    if Keyword.has_key?(opts, :atmosphere_provider) do
      {:error, {:unsupported_option, "propagator_opts", "atmosphere_provider"}}
    else
      {:ok, opts}
    end
  end

  defp maybe_keyword_replace(keyword, key, nil), do: Keyword.delete(keyword, key)

  defp maybe_keyword_replace(keyword, key, value),
    do:
      if(Keyword.has_key?(keyword, key), do: Keyword.replace(keyword, key, value), else: keyword)

  defp outputs(source) do
    with {:ok, outputs} <- required_list(source, "outputs") do
      outputs
      |> Enum.reduce_while({:ok, []}, fn
        output, {:ok, acc} when is_binary(output) ->
          case Map.fetch(@outputs, output) do
            {:ok, output_atom} -> {:cont, {:ok, acc ++ [output_atom]}}
            :error -> {:halt, {:error, {:unsupported_output, output}}}
          end

        output, {:ok, _acc} ->
          {:halt, {:error, {:invalid_output, output}}}
      end)
    end
  end

  defp ground_track_crossings(source) do
    GroundTrackCrossingInput.parse(source)
  end

  defp target_metadata(%{} = spec), do: TargetCatalogInput.metadata(spec)

  defp dataset_options(:error), do: {:ok, []}

  defp dataset_options({:ok, lock}) do
    with {:ok, _} <- Orbital.Studies.DatasetLock.index(lock), do: {:ok, [expected_datasets: lock]}
  end

  defp run_options(source) do
    case Map.get(source, "run_options", %{}) do
      %{} = run_options ->
        with {:ok, known_options} <- known_run_options(run_options),
             {:ok, task_supervisor_options} <- task_supervisor_options(run_options) do
          {:ok, known_options ++ task_supervisor_options}
        end

      _run_options ->
        {:error, {:invalid_field, "run_options"}}
    end
  end

  defp known_run_options(run_options) do
    run_options
    |> Map.drop(["task_supervisor_node", "task_supervisor_nodes"])
    |> known_keyword_map("run_options", @run_option_keys)
  end

  defp task_supervisor_options(%{
         "task_supervisor_node" => _node_name,
         "task_supervisor_nodes" => _node_names
       }),
       do: {:error, {:invalid_field, "run_options.task_supervisor"}}

  defp task_supervisor_options(%{"task_supervisor_nodes" => node_names})
       when is_list(node_names) and node_names != [] do
    node_names
    |> Enum.reduce_while({:ok, []}, fn node_name, {:ok, supervisors} ->
      case task_supervisor(node_name) do
        {:ok, supervisor} -> {:cont, {:ok, supervisors ++ [supervisor]}}
        {:error, reason} -> {:halt, {:error, reason}}
      end
    end)
    |> case do
      {:ok, supervisors} -> {:ok, [task_supervisors: supervisors]}
      {:error, reason} -> {:error, reason}
    end
  end

  defp task_supervisor_options(%{"task_supervisor_nodes" => _node_names}),
    do: {:error, {:invalid_field, "run_options.task_supervisor_nodes"}}

  defp task_supervisor_options(%{"task_supervisor_node" => node_name})
       when is_binary(node_name) and node_name != "" do
    with {:ok, supervisor} <- task_supervisor(node_name) do
      {:ok, [task_supervisor: supervisor]}
    end
  end

  defp task_supervisor_options(%{"task_supervisor_node" => _node_name}),
    do: {:error, {:invalid_field, "run_options.task_supervisor_node"}}

  defp task_supervisor_options(_run_options), do: {:ok, []}

  defp task_supervisor("local"), do: {:ok, Orbital.Astro.ScenarioSupervisor}

  defp task_supervisor(node_name) when is_binary(node_name) and node_name != "" do
    {:ok, {Orbital.Astro.ScenarioSupervisor, String.to_atom(node_name)}}
  end

  defp task_supervisor(_node_name),
    do: {:error, {:invalid_field, "run_options.task_supervisor_nodes"}}

  defp metadata(source) do
    case Map.get(source, "metadata", %{}) do
      metadata when is_map(metadata) -> {:ok, metadata}
      _metadata -> {:error, {:invalid_field, "metadata"}}
    end
  end

  defp seed_manifest(source) do
    case Map.get(source, "seed_manifest", %{}) do
      seed_manifest when is_map(seed_manifest) -> {:ok, seed_manifest}
      _seed_manifest -> {:error, {:invalid_field, "seed_manifest"}}
    end
  end

  defp known_keyword_map(map, field, known_keys) when is_map(map) do
    map
    |> Enum.reduce_while({:ok, []}, fn {key, value}, {:ok, acc} ->
      case Map.fetch(known_keys, key) do
        {:ok, atom_key} -> {:cont, {:ok, acc ++ [{atom_key, value}]}}
        :error -> {:halt, {:error, {:unsupported_option, field, key}}}
      end
    end)
  end

  defp known_keyword_map(_map, field, _known_keys), do: {:error, {:invalid_field, field}}

  defp required(map, key), do: InputField.required(map, key)

  defp required_map(map, key), do: InputField.required_map(map, key)
  defp required_list(map, key), do: InputField.required_list(map, key)
  defp optional_list(map, key), do: InputField.optional_list(map, key)
  defp required_number(map, key), do: InputField.required_number(map, key)
  defp required_number_list(map, key), do: InputField.required_number_list(map, key)
  defp optional_number(map, key), do: InputField.optional_number(map, key)
  defp optional_string(map, key), do: InputField.optional_string(map, key)

  defp optional_boolean(map, key, default),
    do: InputField.optional_boolean(map, key, default)

  defp optional_string(map, key, default), do: InputField.optional_string(map, key, default)

  defp required_positive_integer(map, key),
    do: InputField.required_positive_integer(map, key)

  defp required_non_negative_integer(map, key),
    do: InputField.required_non_negative_integer(map, key)

  defp optional_positive_integer(map, key, default),
    do: InputField.optional_positive_integer(map, key, default)

  defp required_vector(map, key), do: InputField.required_vector(map, key)

  defp validate_non_negative_vector(vector, key),
    do: InputField.validate_non_negative_vector(vector, key)

  defp required_vector_list(map, key), do: InputField.required_vector_list(map, key)
  defp required_atom(map, key), do: InputField.required_atom(map, key)

  defp compact_keyword(keyword) do
    Enum.reject(keyword, fn {_key, value} -> is_nil(value) end)
  end
end
