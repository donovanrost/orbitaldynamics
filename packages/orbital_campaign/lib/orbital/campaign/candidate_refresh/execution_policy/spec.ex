defmodule Orbital.Campaign.CandidateRefresh.ExecutionPolicy.Spec do
  @moduledoc """
  Fixed bundle constants, capabilities, allowlists and limits for the executable candidate-refresh policy.
  """

  alias Orbital.Astro.AccessGeometry
  alias Orbital.Astro.Environment
  alias Orbital.Astro.Environment.ConstantEarthRotationProvider
  alias Orbital.Astro.Environment.ExponentialAtmosphereProvider
  alias Orbital.Astro.Environment.AnalyticSun
  alias Orbital.Astro.Environment.Provider
  alias Orbital.Astro.ForceModels.AtmosphericDrag
  alias Orbital.Astro.Propagators.J2
  alias Orbital.Astro.Propagators.J2Drag
  alias Orbital.Astro.Scenario
  alias Orbital.Events.EventDetectors.AccessWindows
  alias Orbital.Events.EventDetectors.Eclipses
  alias Orbital.Events.EventTiming
  alias Orbital.Foundation.CentralBody
  alias Orbital.Foundation.Epoch
  alias Orbital.Foundation.Frame
  alias Orbital.Foundation.Spacecraft
  alias Orbital.Foundation.StateVector
  alias Orbital.Foundation.SurfaceSite
  alias Orbital.Foundation.Vector3

  @bundle_id "candidate_refresh.earth_j2_drag_access_eclipse.v1"

  @schema_contract "candidate_refresh_execution_policy.v1"

  @execution_mode "offline_deterministic"

  @reserved_key "candidate_refresh_execution_policy"

  @evidence_key "candidate_refresh_execution_evidence"

  @external_case_id "orekit_13_1_7_leo_j2_drag_access_eclipse"

  @output_step_s 10.0

  @max_step_s 10.0

  @root_tolerance_s 1.0e-6

  @root_max_iterations 64

  @max_normalization_depth 32

  @max_collection_size 10_000

  @max_key_bytes 512

  @max_binary_bytes 1_048_576

  @max_visited_terms 100_000

  @max_total_byte_work 4_194_304

  @atmosphere_revision "exponential-reference.v1"

  @earth_rotation_revision "constant-earth-rotation.v1"

  @sun_revision "montenbruck_gill_sun_eme2000.v1"

  @propagator_revision "j2-drag-rk4-10s.v1"

  @access_revision "shared-event-search-hermite-access-1e-6-64.v1"

  @eclipse_revision "finite-sun-conical-contacts.v1"

  @atmosphere_capability ExponentialAtmosphereProvider.capabilities()

  # Preserve the serialized rotation record and fingerprint of the v1 execution policy.
  @earth_rotation_capability ConstantEarthRotationProvider.capabilities()
                             |> put_in(
                               ["parameters", "geometry_model"],
                               "simplified_spherical_earth_rotation"
                             )
                             |> Map.put(
                               "known_limits",
                               Orbital.Astro.Environment.legacy_rotation_limits()
                             )

  @analytic_sun_capability Environment.analytic_sun_direction()

  @propagator_capability J2Drag.capabilities()

  @access_capability Orbital.Events.Events.Products.capabilities(
                       :ground_station_access,
                       :spherical_ground_geometry
                     )

  @eclipse_capability Orbital.Events.Events.Products.capabilities(
                        :finite_sun_spherical_occultation
                      )

  @access_geometry AccessGeometry.legacy_sphere_assumptions()

  @central_body CentralBody.earth()

  @state_numeric_envelope @propagator_capability.supported_numeric_envelope.state

  @spacecraft_numeric_envelope @propagator_capability.supported_numeric_envelope.spacecraft

  @duration_envelope @propagator_capability.duration_envelope_s

  @initial_altitude_envelope @propagator_capability.initial_altitude_envelope_km

  # Declared identifiers are captured at compile time: the policy must not call the executable
  # modules (they are hot-reload checked) to name them.
  @propagator_id J2Drag.id()

  @atmosphere_id ExponentialAtmosphereProvider.id()

  @earth_rotation_id ConstantEarthRotationProvider.id()

  # Allowlisted executable modules by declared identifier. Behaviour implementations use their own
  # `id/0`; other modules declare the identifier here. Identifiers, not module names, are hashed.
  @executable_modules [
    {"events.products", Orbital.Events.Events.Products},
    {"event_search", Orbital.Events.EventSearch},
    {"event_search.source", Orbital.Events.EventSearch.Source},
    {"event_search.function", Orbital.Events.EventSearch.Function},
    {"conical_eclipses", Orbital.Events.EventDetectors.ConicalEclipses},
    {"shadow_geometry", Orbital.Astro.Environment.Shadow},
    {"solar_geometry", Orbital.Astro.Environment.SolarGeometry},
    {"stage_positions", Orbital.Astro.Environment.StagePositions},
    {"ephemeris_time", Orbital.Astro.Environment.EphemerisTime},
    {"sampled_boundary", Orbital.Events.SampledBoundary},
    {"hermite", Orbital.Events.Hermite},
    {"time_scale", Orbital.Foundation.TimeScale},
    {"leap_seconds", Orbital.Foundation.LeapSeconds},
    {"bracketed_root", Orbital.Foundation.BracketedRoot},
    {"boundary_root", Orbital.Events.BoundaryRoot},
    {"event_search.context", Orbital.Events.EventSearch.Context},
    {"arguments", Orbital.Foundation.Arguments},
    {"artifact.json_safety", Orbital.Artifact.JsonSafety},
    {"environment", Environment},
    {"environment.provider", Provider},
    {ExponentialAtmosphereProvider.id(), ExponentialAtmosphereProvider},
    {ConstantEarthRotationProvider.id(), ConstantEarthRotationProvider},
    {AnalyticSun.id(), AnalyticSun},
    {J2Drag.id(), J2Drag},
    {J2.id(), J2},
    {"atmospheric_drag", AtmosphericDrag},
    {AccessWindows.id(), AccessWindows},
    {Eclipses.id(), Eclipses},
    {"access_geometry", AccessGeometry},
    {"event_timing", EventTiming},
    {"vector3", Vector3},
    {"epoch", Epoch},
    {"frame", Frame},
    {"central_body", CentralBody},
    {"surface_site", SurfaceSite},
    {"scenario", Scenario},
    {"spacecraft", Spacecraft},
    {"state_vector", StateVector}
  ]

  @module_allowlist Enum.map(@executable_modules, &elem(&1, 0))

  @execution_module_aliases [
    {"propagator", J2Drag.id()},
    {"atmosphere_provider", ExponentialAtmosphereProvider.id()},
    {"earth_rotation_provider", ConstantEarthRotationProvider.id()},
    {"sun_direction_provider", AnalyticSun.id()},
    {"access_detector", "events.products"},
    {"eclipse_detector", "events.products"}
  ]

  @structured_provider_aliases ~w(atmosphere_provider earth_rotation_provider)

  @serialized_execution_identity_surfaces [
    {~w(propagation module), J2Drag.id()},
    {~w(environment atmosphere_provider module), ExponentialAtmosphereProvider.id()},
    {~w(environment atmosphere_provider evaluation_api), "fetch_captured/3"},
    {~w(environment earth_rotation_provider module), ConstantEarthRotationProvider.id()},
    {~w(access module), "events.products"},
    {~w(eclipse module), "events.products"}
  ]

  @model_limits [
    "single_spacecraft_single_station_exact_bundle_only",
    "earth_eci_j2000_tdb_only",
    "positive_horizon_at_most_24_hours",
    "ten_second_output_cadence_and_fixed_rk4_step",
    "fixed_ballistic_properties_for_full_horizon",
    "built_in_offline_environment_providers_only",
    "constant_earth_rotation_and_analytic_sun",
    "spherical_access_without_terrain_or_refraction",
    "access_roots_bounded_on_interpolated_state_only",
    "spherical_earth_eclipse_without_lunar_occultation",
    "access_only_candidate_generation_eclipse_archive_only",
    "external_validation_applies_to_exact_case_only",
    "no_network_config_source_or_campaign_provider_rereads_after_capture",
    "not_flight_certified"
  ]

  @request_top_level_keys ~w(
    access
    access_detector
    access_source_revision
    atmosphere_provider
    atmosphere_source_revision
    bundle
    bundle_id
    campaign_environment
    central_body
    coverage
    eclipse
    eclipse_detector
    eclipse_source_revision
    environment
    executable_beam_digests
    earth_rotation_provider
    earth_rotation_source_revision
    execution_bundle
    execution_bundle_id
    execution_mode
    ground_station
    initial_state
    model_limits
    module_allowlist
    network_access
    policies
    policy_fingerprint
    propagation
    propagator
    propagator_source_revision
    provider_capabilities
    provider_coverage
    provider_revisions
    refresh_identity_input
    schema_contract
    spacecraft
    sun_direction_provider
    sun_direction_source_revision
  )

  @spacecraft_keys ~w(
    area_m2
    drag_area_m2
    drag_coefficient
    dry_mass_kg
    id
    mass_kg
    propellant_mass_kg
    scenario_id
    spacecraft_id
    total_mass_kg
  )

  @station_keys ~w(
    altitude_km
    ground_station_id
    id
    latitude_deg
    longitude_deg
    minimum_elevation_deg
    station_id
  )

  @initial_state_keys ~w(
    body
    epoch_s
    frame
    position_km
    scenario_id
    snapshot_id
    spacecraft_id
    time_scale
    velocity_km_s
  )

  @coverage_keys ~w(ends_at_s output_step_s starts_at_s)

  @doc false
  def bundle_id, do: @bundle_id
  @doc false
  def schema_contract, do: @schema_contract
  @doc false
  def execution_mode, do: @execution_mode
  @doc false
  def reserved_key, do: @reserved_key
  @doc false
  def evidence_key, do: @evidence_key
  @doc false
  def external_case_id, do: @external_case_id
  @doc false
  def output_step_s, do: @output_step_s
  @doc false
  def max_step_s, do: @max_step_s
  @doc false
  def root_tolerance_s, do: @root_tolerance_s
  @doc false
  def root_max_iterations, do: @root_max_iterations
  @doc false
  def max_normalization_depth, do: @max_normalization_depth
  @doc false
  def max_collection_size, do: @max_collection_size
  @doc false
  def max_key_bytes, do: @max_key_bytes
  @doc false
  def max_binary_bytes, do: @max_binary_bytes
  @doc false
  def max_visited_terms, do: @max_visited_terms
  @doc false
  def max_total_byte_work, do: @max_total_byte_work
  @doc false
  def atmosphere_revision, do: @atmosphere_revision
  @doc false
  def earth_rotation_revision, do: @earth_rotation_revision
  @doc false
  def sun_revision, do: @sun_revision
  @doc false
  def propagator_revision, do: @propagator_revision
  @doc false
  def access_revision, do: @access_revision
  @doc false
  def eclipse_revision, do: @eclipse_revision
  @doc false
  def atmosphere_capability, do: @atmosphere_capability
  @doc false
  def earth_rotation_capability, do: @earth_rotation_capability
  @doc false
  def analytic_sun_capability, do: @analytic_sun_capability
  @doc false
  def propagator_capability, do: @propagator_capability
  @doc false
  def access_capability, do: @access_capability
  @doc false
  def eclipse_capability, do: @eclipse_capability
  @doc false
  def access_geometry, do: @access_geometry
  @doc false
  def central_body, do: @central_body
  @doc false
  def state_numeric_envelope, do: @state_numeric_envelope
  @doc false
  def spacecraft_numeric_envelope, do: @spacecraft_numeric_envelope
  @doc false
  def duration_envelope, do: @duration_envelope
  @doc false
  def initial_altitude_envelope, do: @initial_altitude_envelope
  @doc false
  def propagator_id, do: @propagator_id
  @doc false
  def atmosphere_id, do: @atmosphere_id
  @doc false
  def earth_rotation_id, do: @earth_rotation_id
  @doc false
  def executable_modules, do: @executable_modules
  @doc false
  def module_allowlist, do: @module_allowlist
  @doc false
  def execution_module_aliases, do: @execution_module_aliases
  @doc false
  def structured_provider_aliases, do: @structured_provider_aliases
  @doc false
  def serialized_execution_identity_surfaces, do: @serialized_execution_identity_surfaces
  @doc false
  def model_limits, do: @model_limits
  @doc false
  def request_top_level_keys, do: @request_top_level_keys
  @doc false
  def spacecraft_keys, do: @spacecraft_keys
  @doc false
  def station_keys, do: @station_keys
  @doc false
  def initial_state_keys, do: @initial_state_keys
  @doc false
  def coverage_keys, do: @coverage_keys
end
