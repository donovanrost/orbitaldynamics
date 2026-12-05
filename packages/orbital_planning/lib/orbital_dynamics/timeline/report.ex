defmodule OrbitalDynamics.Timeline.Report do
  @moduledoc """
  Builds the `operational_timeline_report.v1` artifact and classifies timeline rows.
  """

  alias Orbital.Artifact.Encoding

  @schema_contract OrbitalDynamics.Timeline.Model.schema_contract()
  @executed_statuses OrbitalDynamics.Timeline.Model.executed_statuses()
  @terminal_exception_statuses OrbitalDynamics.Activity.Lifecycle.terminal_exception_statuses(
                                 :string
                               )
  @command_health_activity_types ~w(command health_check)
  @command_contact_directions OrbitalDynamics.Timeline.Model.command_contact_directions()

  @doc """
  Builds an `operational_timeline_report.v1` from planned activities.
  """
  def operational_report(activities, opts \\ [])

  @doc false
  def operational_report(%{"schema_contract" => @schema_contract} = report, _opts) do
    report
  end

  @doc false
  def operational_report(%{schema_contract: @schema_contract} = report, opts) do
    report
    |> Encoding.stringify_keys()
    |> operational_report(opts)
  end

  @doc false
  def operational_report(activities, opts) when is_list(activities) do
    source = opts |> Keyword.get(:source, "activities") |> to_string()

    source_assumption = Keyword.get(opts, :source_assumption, source)
    validate_missing_dependencies? = Keyword.get(opts, :validate_missing_dependencies?, false)

    rows =
      activities
      |> Enum.with_index(1)
      |> Enum.map(&OrbitalDynamics.Timeline.Rows.activity_input_to_timeline_row/1)

    rows = OrbitalDynamics.Activity.Normalize.annotate_duplicate_timeline_identity_rows(rows)

    rows =
      OrbitalDynamics.Activity.Normalize.annotate_timeline_integrity_rows(
        rows,
        validate_missing_dependencies?
      )

    rows_by_timeline = OrbitalDynamics.Timeline.Rows.rows_by_timeline_id(rows)

    %{
      "schema_contract" => @schema_contract,
      "model" => "selected_activity_operational_context_summary",
      "source" => source,
      "activity_count" => length(rows),
      "valid_activity_count" => Enum.count(rows, &(&1["invalid_activity_input"] != true)),
      "invalid_activity_input_count" => Enum.count(rows, &(&1["invalid_activity_input"] == true)),
      "invalid_activity_input_ids" =>
        rows
        |> Enum.filter(& &1["invalid_activity_input"])
        |> Enum.map(& &1["activity_id"]),
      "row_count" => length(rows),
      "contact_count" => Enum.count(rows, &contact_timeline_row?/1),
      "command_count" => Enum.count(rows, &command_timeline_row?/1),
      "locked_count" => Enum.count(rows, & &1["locked"]),
      "approved_count" => Enum.count(rows, &approved_timeline_row?/1),
      "executed_count" => Enum.count(rows, &executed_timeline_row?/1),
      "terminal_exception_count" => Enum.count(rows, &terminal_exception_timeline_row?/1),
      "activity_status_counts" => OrbitalDynamics.Timeline.Rows.count_by(rows, "status"),
      "approval_status_counts" => OrbitalDynamics.Timeline.Rows.count_by(rows, "approval_status"),
      "required_operator_action_counts" =>
        OrbitalDynamics.Timeline.Rows.count_by(rows, "required_operator_action"),
      "cadence_import_status_counts" =>
        OrbitalDynamics.Timeline.Rows.count_by(rows, "cadence_import_status"),
      "operational_kind_counts" =>
        OrbitalDynamics.Timeline.Rows.count_by(rows, "operational_kind"),
      "execution_uncertainty_declared_count" =>
        Enum.count(rows, &(&1["execution_uncertainty_status"] == "declared")),
      "execution_uncertainty_missing_count" =>
        Enum.count(rows, &(&1["execution_uncertainty_status"] == "missing")),
      "dependency_count" => Enum.count(rows, &timeline_row_has_dependencies?/1),
      "exclusivity_count" => Enum.count(rows, &timeline_row_has_exclusivity?/1),
      "timeline_integrity_review_count" =>
        Enum.count(rows, &OrbitalDynamics.Timeline.Rows.timeline_integrity_review?/1),
      "timeline_integrity_issue_count" =>
        OrbitalDynamics.Timeline.Rows.timeline_integrity_issue_count(rows),
      "dependency_issue_count" => OrbitalDynamics.Timeline.Integrity.dependency_issue_count(rows),
      "exclusivity_issue_count" =>
        OrbitalDynamics.Timeline.Integrity.exclusivity_issue_count(rows),
      "duplicate_dependency_activity_ids" =>
        OrbitalDynamics.Timeline.Integrity.timeline_integrity_row_list_ids(
          rows,
          "duplicate_dependency_activity_ids"
        ),
      "duplicate_dependency_timeline_ids" =>
        OrbitalDynamics.Timeline.Integrity.timeline_integrity_row_list_ids(
          rows,
          "duplicate_dependency_timeline_ids"
        ),
      "duplicate_exclusivity_activity_ids" =>
        OrbitalDynamics.Timeline.Integrity.timeline_integrity_row_list_ids(
          rows,
          "duplicate_exclusivity_activity_ids"
        ),
      "duplicate_exclusivity_timeline_ids" =>
        OrbitalDynamics.Timeline.Integrity.timeline_integrity_row_list_ids(
          rows,
          "duplicate_exclusivity_timeline_ids"
        ),
      "duplicate_timeline_identity_count" =>
        OrbitalDynamics.Timeline.Rows.duplicate_group_count(rows_by_timeline),
      "duplicate_timeline_identity_activity_count" => duplicate_activity_count(rows_by_timeline),
      "source_window_lineage_count" => Enum.count(rows, & &1["has_source_window"]),
      "model_limits" => OrbitalDynamics.Timeline.Model.model_limits(),
      "rows" => rows,
      "assumptions" => %{
        "execution_boundary" => "planned_not_commanded",
        "source" => source_assumption,
        "timeline_identity" => "derived_when_activity_has_no_persistent_timeline_id",
        "duplicate_timeline_identity" =>
          "duplicate timeline identities are preserved as operator-review collision rows",
        "dependency_model" =>
          "dependencies and exclusivity are checked inside the artifact when referenced rows are present; missing dependency checks are opt-in and schedules are not mutated",
        "missing_dependency_validation" =>
          if(validate_missing_dependencies?, do: "enabled", else: "disabled"),
        "invalid_activity_input" =>
          "activity inputs missing stable identity or activity type are preserved as operator-review rows and excluded from typed activity semantics"
      }
    }
  end

  @doc false
  def operational_report(_activities, _opts),
    do: raise(ArgumentError, "activities must be a list")

  defp duplicate_activity_count(groups) do
    OrbitalDynamics.Timeline.CountSummaryPolicy.duplicate_activity_count(groups)
  end

  @doc false
  def contact_timeline_row?(row) do
    OrbitalDynamics.Timeline.OperationalRowClassificationPolicy.contact?(row)
  end

  @doc false
  def command_timeline_row?(row) do
    OrbitalDynamics.Timeline.OperationalRowClassificationPolicy.command?(
      row,
      @command_health_activity_types,
      @command_contact_directions
    )
  end

  defp provider_result_failure?(result) do
    OrbitalDynamics.Activity.Facet.ProviderResult.failure?(
      result,
      OrbitalDynamics.Activity.Normalize.provider_result_map_value_keys()
    )
  end

  @doc """
  Normalizes provider-shaped contact direction labels into canonical timeline directions.

  Accepts atoms or strings with case, whitespace, and hyphen variants. Unknown
  non-empty values are returned as normalized snake-case strings so review
  artifacts can preserve provider evidence without accepting it as a known
  contact direction.
  """
  def normalize_contact_direction(direction) when direction in [nil, ""] do
    OrbitalDynamics.Activity.Normalize.ContactDirectionNormalizationPolicy.normalize(direction)
  end

  @doc false
  def normalize_contact_direction(direction) do
    OrbitalDynamics.Activity.Normalize.ContactDirectionNormalizationPolicy.normalize(direction)
  end

  defp approved_timeline_row?(row) do
    OrbitalDynamics.Timeline.RowStateClassificationPolicy.approved?(row)
  end

  defp executed_timeline_row?(row) do
    OrbitalDynamics.Timeline.RowStateClassificationPolicy.executed?(row, @executed_statuses)
  end

  defp terminal_exception_timeline_row?(row) do
    OrbitalDynamics.Timeline.TerminalExceptionPolicy.terminal?(
      row,
      @terminal_exception_statuses,
      &provider_result_failure?/1
    )
  end

  defp timeline_row_has_dependencies?(row) do
    OrbitalDynamics.Timeline.RelationshipPresencePolicy.has_dependencies?(row)
  end

  defp timeline_row_has_exclusivity?(row) do
    OrbitalDynamics.Timeline.RelationshipPresencePolicy.has_exclusivity?(row)
  end
end
