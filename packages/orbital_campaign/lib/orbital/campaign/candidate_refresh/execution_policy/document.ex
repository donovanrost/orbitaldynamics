defmodule Orbital.Campaign.CandidateRefresh.ExecutionPolicy.Document do
  @moduledoc """
  Policy document construction and capture-time assertions.
  """

  alias Orbital.Astro.Environment
  alias Orbital.Campaign.CandidateRefresh.ExecutionPolicy
  alias Orbital.Campaign.CandidateRefresh.ExecutionPolicy.Executables
  alias Orbital.Campaign.CandidateRefresh.ExecutionPolicy.Identity
  alias Orbital.Campaign.CandidateRefresh.ExecutionPolicy.Inputs
  alias Orbital.Campaign.CandidateRefresh.ExecutionPolicy.JsonTerms
  alias Orbital.Campaign.CandidateRefresh.ExecutionPolicy.Spec

  @access_capability Spec.access_capability()
  @access_geometry Spec.access_geometry()
  @access_revision Spec.access_revision()
  @atmosphere_capability Spec.atmosphere_capability()
  @atmosphere_id Spec.atmosphere_id()
  @atmosphere_revision Spec.atmosphere_revision()
  @bundle_id Spec.bundle_id()
  @central_body Spec.central_body()
  @earth_rotation_capability Spec.earth_rotation_capability()
  @earth_rotation_id Spec.earth_rotation_id()
  @earth_rotation_revision Spec.earth_rotation_revision()
  @eclipse_capability Spec.eclipse_capability()
  @eclipse_revision Spec.eclipse_revision()
  @execution_mode Spec.execution_mode()
  @fixed_sun_capability Spec.fixed_sun_capability()
  @max_step_s Spec.max_step_s()
  @model_limits Spec.model_limits()
  @module_allowlist Spec.module_allowlist()
  @output_step_s Spec.output_step_s()
  @propagator_capability Spec.propagator_capability()
  @propagator_id Spec.propagator_id()
  @propagator_revision Spec.propagator_revision()
  @root_max_iterations Spec.root_max_iterations()
  @root_tolerance_s Spec.root_tolerance_s()
  @schema_contract Spec.schema_contract()
  @sun_revision Spec.sun_revision()

  @doc false
  def build_document(request) do
    try do
      with :ok <- Environment.validate_provider_capability(@atmosphere_capability),
           :ok <- Environment.validate_provider_capability(@earth_rotation_capability),
           :ok <- Environment.validate_capability(@fixed_sun_capability),
           :ok <- validate_offline_capability(@atmosphere_capability, :atmosphere),
           :ok <- validate_offline_capability(@earth_rotation_capability, :earth_rotation),
           :ok <-
             validate_provider_coverage(
               @atmosphere_capability,
               request.coverage,
               :density_kg_m3
             ),
           :ok <-
             validate_provider_coverage(
               @earth_rotation_capability,
               request.coverage,
               :earth_rotation
             ),
           {:ok, executable_beam_digests} <- Executables.current_executable_beam_digests() do
        raw_document =
          captured_document(
            request,
            @atmosphere_capability,
            @earth_rotation_capability,
            @fixed_sun_capability,
            @propagator_capability,
            @access_capability,
            @eclipse_capability,
            executable_beam_digests
          )

        with {:ok, document} <- JsonTerms.normalize_internal_value(raw_document, "$capture") do
          {:ok,
           Map.put(
             document,
             "policy_fingerprint",
             JsonTerms.fingerprint_normalized(document)
           )}
        end
      end
    rescue
      error -> {:error, {:policy_capture_exception, error.__struct__}}
    catch
      kind, reason -> {:error, {:policy_capture_throw, kind, reason}}
    end
  end

  defp captured_document(
         request,
         atmosphere,
         earth_rotation,
         fixed_sun,
         propagator_capability,
         access_capability,
         eclipse_capability,
         executable_beam_digests
       ) do
    provider_capabilities = %{
      "atmosphere" => atmosphere,
      "earth_rotation" => earth_rotation,
      "sun_direction" => fixed_sun
    }

    provider_revisions = %{
      "atmosphere" => @atmosphere_revision,
      "earth_rotation" => @earth_rotation_revision,
      "sun_direction" => @sun_revision
    }

    provider_coverage = %{
      "atmosphere" => atmosphere["coverage"],
      "earth_rotation" => earth_rotation["coverage"],
      "requested_horizon" => request.coverage
    }

    %{
      "schema_contract" => @schema_contract,
      "bundle_id" => @bundle_id,
      "execution_mode" => @execution_mode,
      "network_access" => false,
      "module_allowlist" => @module_allowlist,
      "executable_beam_digests" => executable_beam_digests,
      "spacecraft" => request.spacecraft,
      "ground_station" => request.ground_station,
      "initial_state" => request.initial_state,
      "coverage" => request.coverage,
      "refresh_identity_input" => request.refresh_identity_input,
      "central_body" => %{
        "name" => "earth",
        "mu_km3_s2" => @central_body.mu_km3_s2,
        "equatorial_radius_km" => @central_body.equatorial_radius_km,
        "j2" => @central_body.j2
      },
      "propagation" => %{
        "module" => @propagator_id,
        "source_revision" => @propagator_revision,
        "force_models" => ["point_mass_two_body", "j2", "atmospheric_drag"],
        "numerical_method" => "rk4_fixed_step",
        "max_step_s" => @max_step_s,
        "output_step_s" => @output_step_s,
        "capability" => propagator_capability
      },
      "environment" => %{
        "mode" => "built_in_offline_fixed",
        "atmosphere_provider" => %{
          "module" => @atmosphere_id,
          "evaluation_api" => "fetch_captured/3",
          "source_revision" => @atmosphere_revision,
          "capability" => atmosphere
        },
        "earth_rotation_provider" => %{
          "module" => @earth_rotation_id,
          "source_revision" => @earth_rotation_revision,
          "capability" => earth_rotation
        },
        "sun_direction" => %{
          "source_revision" => @sun_revision,
          "vector_eci_j2000" => [1.0, 0.0, 0.0],
          "capability" => fixed_sun
        }
      },
      "access" => %{
        "module" => "events.products",
        "evaluation_api" => "access/2",
        "source_revision" => @access_revision,
        "geometry" => @access_geometry,
        "boundary_refinement" => "shared_scalar_bisection",
        "root_solver" => "bisection",
        "root_tolerance_s" => @root_tolerance_s,
        "root_max_iterations" => @root_max_iterations,
        "capability" => access_capability
      },
      "eclipse" => %{
        "module" => "events.products",
        "evaluation_api" => "eclipse/2",
        "source_revision" => @eclipse_revision,
        "shadow_model" => "cylindrical_central_body_shadow",
        "interpolation" => "cubic_hermite",
        "candidate_source" => false,
        "archive_only" => true,
        "capability" => eclipse_capability
      },
      "provider_capabilities" => provider_capabilities,
      "provider_revisions" => provider_revisions,
      "provider_coverage" => provider_coverage,
      "model_limits" => @model_limits
    }
  end

  defp validate_provider_coverage(capability, coverage, output) do
    request = %{
      starts_at_s: coverage["starts_at_s"],
      ends_at_s: coverage["ends_at_s"],
      body: :earth,
      output: output
    }

    if Environment.provider_supports_request?(capability, request),
      do: :ok,
      else: {:error, {:unsupported_provider_coverage, output}}
  end

  defp validate_offline_capability(%{"network_access" => false}, _provider), do: :ok

  defp validate_offline_capability(%{"network_access" => true}, provider),
    do: {:error, {:network_provider_rejected, provider}}

  defp validate_offline_capability(_capability, provider),
    do: {:error, {:invalid_network_policy, provider}}

  @doc false
  def validate_assertions(raw, document) do
    full_policy? =
      Inputs.has_alias?(raw, ["schema_contract"]) or
        Inputs.has_alias?(raw, ["policy_fingerprint"])

    if full_policy? do
      with :ok <- ExecutionPolicy.verify_executable_modules(raw) do
        if raw == document,
          do: :ok,
          else: {:error, :captured_policy_drift}
      end
    else
      validate_partial_assertions(raw, document)
    end
  end

  defp validate_partial_assertions(raw, document) do
    assertions = [
      {"schema_contract", ["schema_contract"]},
      {"execution_mode", ["execution_mode"]},
      {"network_access", ["network_access"]},
      {"module_allowlist", ["module_allowlist"]},
      {"executable_beam_digests", ["executable_beam_digests"]},
      {"central_body", ["central_body"]},
      {"propagation", ["propagation"]},
      {"environment", ["environment"]},
      {"access", ["access"]},
      {"eclipse", ["eclipse"]},
      {"provider_capabilities", ["provider_capabilities"]},
      {"provider_revisions", ["provider_revisions"]},
      {"provider_coverage", ["provider_coverage"]},
      {"policy_fingerprint", ["policy_fingerprint"]},
      {"model_limits", ["model_limits"]}
    ]

    Enum.reduce_while(assertions, :ok, fn {document_field, aliases}, :ok ->
      case Inputs.optional_alias_value(raw, aliases) do
        :missing ->
          {:cont, :ok}

        {:ok, asserted} ->
          if asserted == document[document_field],
            do: {:cont, :ok},
            else: {:halt, {:error, {:policy_drift, document_field}}}

        {:error, reason} ->
          {:halt, {:error, reason}}
      end
    end)
  end

  @doc false
  def require_capture_inputs(request) do
    cond do
      not is_map(request.spacecraft) ->
        {:error, {:missing_policy_input, :spacecraft}}

      not is_map(request.ground_station) ->
        {:error, {:missing_policy_input, :ground_station}}

      not is_map(request.initial_state) ->
        {:error, {:missing_policy_input, :initial_state}}

      not is_map(request.coverage) ->
        {:error, {:missing_policy_input, :coverage}}

      not is_map(request.refresh_identity_input) ->
        {:error, {:missing_policy_input, :refresh_identity_input}}

      request.spacecraft["spacecraft_id"] != request.initial_state["spacecraft_id"] ->
        {:error, {:policy_state_mismatch, :spacecraft_id}}

      request.spacecraft["scenario_id"] != request.initial_state["scenario_id"] ->
        {:error, {:policy_state_mismatch, :scenario_id}}

      request.coverage["starts_at_s"] != request.initial_state["epoch_s"] ->
        {:error, {:policy_state_mismatch, :epoch_s}}

      true ->
        Identity.validate_refresh_identity_input(request)
    end
  end
end
