defmodule OrbitalDynamics do
  @moduledoc """
  The thin top-level facade of the distribution package.

  Each package's modules are its API (see `refactor/PLAN.md`). This module keeps only what has no
  lower owner: artifact validation, the schema export entry points, the capability catalogue
  that aggregates every package's capabilities, and the study entry point. The catalogue
  aggregation itself is `Orbital.Artifact.Catalog` over the `:artifact_catalogs` registered by
  every package, including `OrbitalDynamics.Contracts.CentralCatalog` and
  `OrbitalDynamics.SpecCatalog` of this package.
  """

  alias Orbital.Activity
  alias Orbital.Activity.TemplateCatalog, as: ActivityTemplateCatalog
  alias Orbital.Astro.Environment
  alias Orbital.Astro.ForceModels.AtmosphericDrag
  alias Orbital.Astro.FrameTransform
  alias Orbital.Astro.Propagators.J2
  alias Orbital.Astro.Propagators.J2Drag
  alias Orbital.Astro.Propagators.TwoBody
  alias Orbital.Astro.Propagators.TwoBodyDrag
  alias Orbital.Contacts.ContactPlanning.CommandWindow
  alias Orbital.Contacts.ContactPlanning.ContactAllocation
  alias Orbital.Contacts.ContactPlanning.ContactContention
  alias Orbital.Contacts.ContactPlanning.ContactIntent
  alias Orbital.Contacts.ContactPlanning.LinkCapacity
  alias Orbital.Contacts.GroundNetwork.ContactFilter
  alias Orbital.Contacts.GroundNetwork.StationCalendar
  alias Orbital.Foundation.OrbitElements
  alias Orbital.Governance.ManeuverReview
  alias Orbital.Governance.Policy
  alias Orbital.Link.DownlinkLinkBudget
  alias Orbital.Optimization.Comparison
  alias Orbital.Optimization.LocalSearch
  alias Orbital.Optimization.LocalSearchCertificate
  alias Orbital.Optimization.Search.Grid
  alias Orbital.Optimization.Search.Local
  alias Orbital.Optimization.Search.MonteCarlo
  alias Orbital.OrbitData
  alias Orbital.PropagatorsNx.J2ExlaCpu
  alias Orbital.PropagatorsNx.TwoBodyExlaCpu
  alias Orbital.PropagatorsNx.TwoBodyNx
  alias Orbital.PropagatorsNx.TwoBodyNxCompiled
  alias Orbital.Resources.ResourceFilter
  alias Orbital.Resources.ResourceProjection
  alias Orbital.Resources.ResourceStateTrace
  alias Orbital.Resources.ResourceSummary
  alias Orbital.Resources.SubsystemModel
  alias Orbital.Studies.ResultSet.Report, as: ResultSetReport
  alias Orbital.Studies.Runner, as: StudyRunner
  alias Orbital.Studies.Study
  alias Orbital.Timeline
  alias Orbital.Timeline.Feedback, as: TimelineFeedback
  alias OrbitalDynamics.CampaignPlanner.GreedyOptimizerContract
  alias OrbitalDynamics.CampaignPlanner.HardFeasibility
  alias OrbitalDynamics.CandidateRefresh
  alias OrbitalDynamics.Constraints.ArtifactMetric
  alias OrbitalDynamics.Constraints.CampaignLocal
  alias OrbitalDynamics.HandoffManifest
  alias OrbitalDynamics.OperationalReadiness
  alias OrbitalDynamics.OperatorReview
  alias OrbitalDynamics.Schema
  alias OrbitalDynamics.Validation

  @doc """
  Runs a study-level workflow and returns a result set.
  """
  def run_study(%Study{} = study, opts \\ []) do
    StudyRunner.run(study, opts)
  end

  @doc """
  Returns the public capability metadata for analysis and planning surfaces.

  The catalog is a discovery API for application callers. It exposes the same
  model labels, validation levels, artifact contracts, and known-limit metadata
  declared by the underlying modules without running a study or planner.
  """
  def capability_catalog do
    %{
      analysis: %{
        propagator: TwoBody.capabilities(),
        force_models: %{
          atmospheric_drag: AtmosphericDrag.capabilities()
        },
        propagators: %{
          two_body: TwoBody.capabilities(),
          two_body_drag: TwoBodyDrag.capabilities(),
          j2: J2.capabilities(),
          j2_drag: J2Drag.capabilities(),
          two_body_nx: TwoBodyNx.capabilities(),
          two_body_nx_compiled: TwoBodyNxCompiled.capabilities(),
          two_body_exla_cpu: TwoBodyExlaCpu.capabilities(),
          j2_exla_cpu: J2ExlaCpu.capabilities()
        },
        access_windows: Orbital.Events.Events.Products.capabilities(:ground_station_access),
        eclipses: Orbital.Events.Events.Products.capabilities(:cylindrical_central_body_shadow),
        ground_track_crossings:
          Orbital.Events.Events.Products.capabilities(:ground_track_crossing),
        target_visibility: Orbital.Events.Events.Products.capabilities(:target_visibility),
        frame_transform: FrameTransform.capabilities(),
        orbit_elements: OrbitElements.capabilities(),
        orbit_data: OrbitData.capabilities()
      },
      planning: %{
        mission_plan_activity: Activity.capabilities(),
        activity_templates: ActivityTemplateCatalog.capabilities(),
        candidate_refresh: CandidateRefresh.capabilities(),
        optimizer: optimizer_capabilities(),
        subsystem_models: SubsystemModel.capabilities(),
        search: %{
          grid: Grid.capabilities(),
          local: Local.capabilities(),
          monte_carlo: MonteCarlo.capabilities()
        }
      },
      operations: %{
        timeline: Timeline.capabilities(),
        timeline_feedback: TimelineFeedback.capabilities(),
        command_window: CommandWindow.capabilities(),
        contact_intent: ContactIntent.capabilities(),
        station_calendar: with_handoff_artifacts(StationCalendar.capabilities()),
        contact_contention: ContactContention.capabilities(),
        contact_allocation: with_handoff_artifacts(ContactAllocation.capabilities()),
        downlink_link_budget: DownlinkLinkBudget.capabilities(),
        link_capacity: LinkCapacity.capabilities(),
        contact_filter: ContactFilter.capabilities(),
        resource_summary:
          Map.merge(
            ResourceSummary.capabilities(),
            ResourceProjection.summary_roll_forward_capabilities()
          ),
        resource_filter: ResourceFilter.capabilities(),
        resource_projection: with_handoff_artifacts(ResourceProjection.capabilities()),
        resource_state_trace: ResourceStateTrace.capabilities(),
        policy: Policy.capabilities(),
        operator_review: OperatorReview.capabilities(),
        maneuver_review: ManeuverReview.capabilities(),
        scheduler_handoff: HandoffManifest.capabilities(),
        operational_readiness: OperationalReadiness.capabilities()
      },
      environment: %{
        models: Environment.model_capabilities(),
        providers: Environment.provider_capabilities()
      },
      constraints: %{
        artifact_metric: ArtifactMetric.capabilities(),
        campaign_local: CampaignLocal.capabilities()
      },
      validation: %{
        schema: Schema.capabilities(),
        models: Validation.capabilities()
      },
      reporting: reporting_capabilities()
    }
  end

  @doc """
  Returns the public capability catalog as a lintable, JSON-facing artifact map.
  """
  def capability_catalog_artifact do
    capability_catalog()
    |> json_safe_capability_value()
    |> Map.merge(%{
      "schema_contract" => "capability_catalog.v1",
      "schema_version" => 1,
      "model" => "public_capability_catalog"
    })
  end

  @doc """
  Returns the executable artifact contracts known to the schema registry.
  """
  def artifact_contracts do
    Schema.contracts()
  end

  @doc """
  Validates an artifact map against the inferred or requested schema contract.
  """
  def validate_artifact(artifact, opts \\ []) do
    Schema.validate_artifact(artifact, opts)
  end

  @doc """
  Builds a `schema_validation_report.v1` artifact for one artifact map.
  """
  def schema_validation_report(artifact, opts \\ []) do
    Schema.validation_report(artifact, opts)
  end

  @doc """
  Exports a compatibility JSON Schema for one artifact contract.
  """
  def artifact_json_schema(name) do
    Schema.json_schema(name)
  end

  @doc """
  Exports the compatibility JSON Schema bundle for all public artifact contracts.
  """
  def artifact_json_schema_bundle do
    Schema.json_schema_bundle()
  end

  # Lower-layer modules do not name the artifacts that consume them. The review package
  # and import manifest are top-package artifacts, so the catalogue declares here that
  # these capabilities hand off through them.
  @review_handoff_artifacts ["operator_review_package.v2", "scheduler_handoff_manifest.v2"]

  defp with_handoff_artifacts(capabilities),
    do: Map.put(capabilities, :handoff_artifacts, @review_handoff_artifacts)

  defp json_safe_capability_value(%{} = map) do
    Map.new(map, fn {key, value} ->
      {json_safe_capability_key(key), json_safe_capability_value(value)}
    end)
  end

  defp json_safe_capability_value(value) when is_tuple(value),
    do: value |> Tuple.to_list() |> json_safe_capability_value()

  defp json_safe_capability_value(values) when is_list(values),
    do: Enum.map(values, &json_safe_capability_value/1)

  defp json_safe_capability_value(nil), do: :null
  defp json_safe_capability_value(:null), do: :null
  defp json_safe_capability_value(value) when is_boolean(value), do: value
  defp json_safe_capability_value(value) when is_atom(value), do: Atom.to_string(value)
  defp json_safe_capability_value(value), do: value
  defp json_safe_capability_key(key) when is_atom(key), do: Atom.to_string(key)
  defp json_safe_capability_key(key) when is_binary(key), do: key
  defp json_safe_capability_key(key), do: to_string(key)

  # orbital_bench is dev/test only, so the benchmark reporting capability is declared only when
  # it is loaded. Called through apply/3 because the module may be absent in a release.
  defp reporting_capabilities do
    benchmark_report = OrbitalDynamics.Benchmark.Study.Report

    if Code.ensure_loaded?(benchmark_report) do
      %{
        result_set: ResultSetReport.capabilities(),
        study_benchmark: apply(benchmark_report, :capabilities, [])
      }
    else
      %{result_set: ResultSetReport.capabilities()}
    end
  end

  defp optimizer_capabilities do
    %{
      artifact_contract: "optimizer_contract.v1",
      models: [GreedyOptimizerContract.model()],
      local_search_models: [LocalSearch.model()],
      comparison_models: Comparison.models(),
      validation_level: :artifact_contract,
      local_search_validation_level: :input_validated,
      local_search_generator: Local.capabilities().model,
      local_search_deterministic_ordering: LocalSearch.deterministic_ordering(),
      local_search_model_limits: LocalSearch.model_limits(),
      local_search_hard_feasibility: HardFeasibility.capabilities(),
      local_search_optimization_certificate: LocalSearchCertificate.capabilities(),
      public_facades: [
        :explainable_local_search,
        :certified_local_search,
        :verify_local_search_certificate
      ],
      deterministic_ordering: [
        :score_descending,
        :start_time_ascending,
        :id_ascending,
        :scenario_score_descending,
        :scenario_id_ascending
      ],
      preserved_lineage_fields: GreedyOptimizerContract.preserved_lineage_fields(),
      known_limits: GreedyOptimizerContract.known_limits()
    }
  end
end
