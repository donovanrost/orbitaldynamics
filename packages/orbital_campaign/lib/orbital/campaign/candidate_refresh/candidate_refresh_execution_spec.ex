defmodule Orbital.Campaign.CandidateRefresh.CandidateRefreshExecutionSpec do
  @moduledoc false

  use Orbital.Artifact.Spec,
    contract: "candidate_refresh_execution.v2",
    family: "candidate_refresh_execution",
    version: 2,
    nested_contracts: [],
    closed: true

  field :schema_contract, :string, required: true, const: "candidate_refresh_execution.v2"

  field :bundle_id, :string,
    required: true,
    const: "candidate_refresh.earth_j2_drag_access_eclipse.v2"

  field :execution_mode, :string, required: true, const: "offline_deterministic"
  field :policy_fingerprint, :string, required: true, pattern: Orbital.Artifact.Patterns.sha256()
  field :refresh_id, :stable_id, required: true
  field :study_id, :stable_id, required: true
  field :snapshot_id, :stable_id, required: true
  field :spacecraft_id, :stable_id, required: true
  field :scenario_id, :stable_id, required: true
  field :ground_station_id, :stable_id, required: true

  field :evidence, :object, required: true, closed: true do
    field :scenario_id, :stable_id, required: true
    field :ground_station_id, :stable_id, required: true
    field :trajectory_sample_count, :integer, required: true, min: 2

    field :access_windows_sha256, :string,
      required: true,
      pattern: Orbital.Artifact.Patterns.sha256()

    field :eclipse_intervals_sha256, :string,
      required: true,
      pattern: Orbital.Artifact.Patterns.sha256()

    field :candidate_source_windows_sha256, :string,
      required: true,
      pattern: Orbital.Artifact.Patterns.sha256()
  end

  field :counts, :object, required: true, closed: true do
    field :spacecraft_state_count, :integer, required: true, min: 0
    field :ground_station_count, :integer, required: true, min: 0
    field :trajectory_count, :integer, required: true, min: 0
    field :trajectory_sample_count, :integer, required: true, min: 0
    field :event_result_count, :integer, required: true, min: 0
    field :access_window_count, :integer, required: true, min: 0
    field :eclipse_interval_count, :integer, required: true, min: 0
    field :candidate_activity_count, :integer, required: true, min: 0
    field :downlink_candidate_count, :integer, required: true, min: 0
  end

  field :policies, :object, required: true, closed: true do
    field :propagation, :map, required: true
    field :environment, :map, required: true
    field :access, :map, required: true
    field :eclipse, :map, required: true
  end

  field :external_validation, :object, required: true, closed: true do
    field :dataset, :object, required: true, closed: true do
      field :ref, :string,
        required: true,
        const: Orbital.Campaign.CandidateRefresh.ExecutionPolicy.Spec.external_dataset()["ref"]

      field :version, :string,
        required: true,
        const:
          Orbital.Campaign.CandidateRefresh.ExecutionPolicy.Spec.external_dataset()["version"]
    end

    field :validation_scope, :string, required: true, const: "exact_case_propagation_only"
    field :status, :string, required: true, const: "referenced_not_evaluated_by_runner"
  end

  field :model_limits, list_of(:string),
    required: true,
    const: [
      "single_spacecraft_single_station_exact_bundle_only",
      "earth_eci_j2000_tdb_only",
      "positive_horizon_at_most_24_hours",
      "ten_second_output_cadence_and_fixed_rk4_step",
      "fixed_ballistic_properties_for_full_horizon",
      "built_in_offline_environment_providers_only",
      "constant_rate_atmosphere_co_rotation_about_eme2000_z",
      "analytic_sun_without_lunar_occultation",
      "geometric_elevation_without_terrain_or_refraction",
      "access_roots_bounded_on_interpolated_state_only",
      "spherical_earth_eclipse_without_lunar_occultation",
      "access_only_candidate_generation_eclipse_archive_only",
      "external_validation_applies_to_exact_case_only",
      "no_network_config_source_or_campaign_provider_rereads_after_capture",
      "not_flight_certified"
    ]

  # Bridge: the hand validator still owns the cross-field checks.
  def semantic_checks(artifact, _path),
    do:
      Orbital.Campaign.CandidateRefresh.CandidateRefreshExecutionSpec.Checks.validate_standalone(
        [],
        artifact
      )
end
