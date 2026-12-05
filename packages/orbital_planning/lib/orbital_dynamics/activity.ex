defmodule OrbitalDynamics.Activity do
  @moduledoc """
  Typed mission timeline activities.

  An activity is a small core (identity, interval, status/approval/lock, dependencies,
  exclusivity, source window, provenance) plus five optional facet structs:
  `contact` (station calendar and reservations), `link` (data volume, delivery, rates,
  link quality), `resource` (margins, battery, availability), `observation`
  (collection, objectives, realized outcomes) and `thermal_pointing`. The facet fields
  and their validation are declared once in `OrbitalDynamics.Activity.Facets`.

  `:impulsive_burn` activities compile into maneuver structs. Operational
  activities are preserved as plan metadata with status, approval, lock,
  dependency, exclusivity, provenance, and source-window fields so downstream
  planners can reason about operator boundaries without owning execution.

  ## Temporary compatibility layer

  `get/2`, `put/3` and the flat-map codec (`to_map/1`, `from_map!/1`) address facet
  fields by their old flat names (synonyms resolve to the canonical field). F2b
  moves consumers to facet access; F2c deletes the layer.
  """

  alias Orbital.Artifact.Encoding
  alias Orbital.Foundation.ContactDirection

  alias Orbital.Foundation.{Frame, Vector3}

  alias OrbitalDynamics.Activity.{
    CollectionInput,
    ExecutionUncertaintyInput,
    Facets,
    IdentifierInput,
    Lifecycle,
    PreconditionSummary,
    ScalarInput
  }

  @activity_types [
    :coast,
    :impulsive_burn,
    :observe,
    :downlink,
    :slew,
    :attitude,
    :command,
    :tracking,
    :health_check,
    :planned_contact
  ]
  @contact_directions [:downlink, :uplink, :command, :tracking, :health_check]
  @contact_direction_aliases ContactDirection.atom_aliases()
  @unit_interval_fields [
    :fuel_margin,
    :power_margin,
    :storage_margin,
    :downlink_margin,
    :battery_state_of_charge
  ]
  @unit_interval_field_aliases Map.new(
                                 @unit_interval_fields,
                                 &{&1, Facets.source_names(:resource, &1)}
                               )
  @core_preserved_fields [
    :status,
    :approval_status,
    :locked,
    :timeline_id,
    :scenario_id,
    :spacecraft_id,
    :dependencies,
    :dependency_activity_ids,
    :dependency_timeline_ids,
    :exclusive_with_activity_ids,
    :exclusive_with_timeline_ids,
    :exclusivity_group,
    :source_window_id,
    :source_window_type,
    :source_window,
    :cadence_import,
    :execution_uncertainty,
    :provenance,
    :metadata
  ]
  @precondition_statuses ~w(blocked clear review_required)
  @precondition_types Enum.sort(
                        [
                          "activity_type_incompatible",
                          "activity_type_suppressed",
                          "antenna_unavailable",
                          "command_authority_missing",
                          "command_safety_failed",
                          "command_safety_unchecked",
                          "degraded_mode",
                          "payload_unavailable",
                          "resource_block_declared",
                          "spacecraft_unavailable",
                          "subsystem_state_required"
                        ] ++ Enum.map(@unit_interval_fields, &"#{&1}_depleted")
                      )
  @precondition_row_semantics [
    :precondition_status,
    :blocked_precondition_count,
    :review_precondition_count,
    :blocked_precondition_types,
    :review_precondition_types,
    :precondition_rows
  ]

  @facet_keys Facets.facets()

  @enforce_keys [:id, :type]
  defstruct [
              :id,
              :type,
              :timeline_id,
              :scenario_id,
              :spacecraft_id,
              :start_s,
              :end_s,
              :epoch_s,
              :delta_v_km_s,
              :frame,
              :target_id,
              :ground_station_id,
              :direction,
              :status,
              :approval_status,
              :locked?,
              :dependencies,
              :dependency_activity_ids,
              :dependency_timeline_ids,
              :exclusive_with_activity_ids,
              :exclusive_with_timeline_ids,
              :exclusivity_group,
              :source_window_id,
              :source_window_type,
              :source_window,
              :cadence_import,
              :execution_uncertainty,
              :provenance,
              metadata: %{},
              allow_overlap?: false
            ] ++ Enum.map(@facet_keys, &{&1, nil})

  @type id :: atom() | String.t()
  @type t :: %__MODULE__{
          id: id(),
          type: atom(),
          timeline_id: id() | nil,
          scenario_id: id() | nil,
          spacecraft_id: id() | nil,
          start_s: number() | nil,
          end_s: number() | nil,
          epoch_s: number() | nil,
          delta_v_km_s: {number(), number(), number()} | nil,
          frame: Frame.t() | nil,
          target_id: id() | nil,
          ground_station_id: id() | nil,
          direction: atom() | nil,
          status: atom(),
          approval_status: atom(),
          locked?: boolean(),
          dependencies: [term()],
          dependency_activity_ids: [term()],
          dependency_timeline_ids: [term()],
          exclusive_with_activity_ids: [term()],
          exclusive_with_timeline_ids: [term()],
          exclusivity_group: id() | nil,
          source_window_id: id() | nil,
          source_window_type: id() | nil,
          source_window: map() | nil,
          cadence_import: map() | nil,
          execution_uncertainty: map() | nil,
          provenance: map(),
          metadata: map(),
          allow_overlap?: boolean(),
          contact: OrbitalDynamics.Activity.Contact.t(),
          link: OrbitalDynamics.Activity.Link.t(),
          resource: OrbitalDynamics.Activity.Resource.t(),
          observation: OrbitalDynamics.Activity.Observation.t(),
          thermal_pointing: OrbitalDynamics.Activity.ThermalPointing.t()
        }

  @doc """
  Declares the typed mission-plan activity model and artifact boundary helpers.
  """
  def capabilities do
    %{
      model: :typed_mission_plan_activity,
      validation_level: :artifact_contract,
      activity_types: @activity_types,
      activity_statuses: Lifecycle.activity_statuses(),
      approval_statuses: Lifecycle.approval_statuses(),
      contact_directions: @contact_directions,
      contact_direction_aliases: @contact_direction_aliases,
      artifact_boundaries: [
        :from_atom_keyed_map,
        :from_string_keyed_map,
        :activity_type_alias,
        :to_string_keyed_artifact_map
      ],
      type_aliases: [{:activity_type, :type}],
      lifecycle_event_aliases: Lifecycle.event_aliases(),
      activity_status_aliases: Lifecycle.activity_status_aliases(),
      approval_status_aliases: Lifecycle.approval_status_aliases(),
      transition_helpers: [
        :put_status,
        :status_transition,
        :transition_status,
        :precondition_summary,
        :put_approval_status,
        :approval_transition,
        :transition_approval_status,
        :apply_lifecycle_event,
        :approve,
        :reject,
        :lock,
        :start_execution,
        :record_execution,
        :record_completion,
        :record_partial,
        :record_failure,
        :record_miss,
        :delay,
        :cancel
      ],
      lifecycle_preservation_semantics: [
        :approval_updates_preserve_terminal_or_executed_status,
        :lock_updates_preserve_terminal_or_executed_status
      ],
      precondition_statuses: @precondition_statuses,
      precondition_types: @precondition_types,
      precondition_row_semantics: @precondition_row_semantics,
      public_facades: [
        :mission_plan_activity_from_map,
        :mission_plan_activity_to_artifact_map,
        :mission_plan_activity_put_status,
        :mission_plan_activity_status_transition,
        :mission_plan_activity_transition_status,
        :mission_plan_activity_precondition_summary,
        :mission_plan_activity_put_approval_status,
        :mission_plan_activity_approval_transition,
        :mission_plan_activity_transition_approval_status,
        :mission_plan_activity_apply_lifecycle_event,
        :mission_plan_activity_approve,
        :mission_plan_activity_reject,
        :mission_plan_activity_lock,
        :mission_plan_activity_start_execution,
        :mission_plan_activity_record_execution,
        :mission_plan_activity_record_completion,
        :mission_plan_activity_record_partial,
        :mission_plan_activity_record_failure,
        :mission_plan_activity_record_miss,
        :mission_plan_activity_delay,
        :mission_plan_activity_cancel
      ],
      time_aliases: [
        {:start_s, :starts_at_s},
        {:end_s, :ends_at_s}
      ],
      unit_interval_fields: @unit_interval_fields,
      unit_interval_field_aliases: @unit_interval_field_aliases,
      preserved_fields: @core_preserved_fields ++ Facets.flat_names(),
      known_limits: [
        :artifact_level_only,
        :no_schedule_mutation,
        :no_command_execution
      ]
    }
  end

  @doc """
  Returns a copy of an activity with a validated lifecycle status.
  """
  def put_status!(%__MODULE__{} = activity, status) do
    Map.put(activity, :status, required_activity_status_atom!(status))
  end

  @doc """
  Describes whether a lifecycle status transition is safe to apply automatically.

  The result is artifact state only. It does not mutate schedules, approve
  external workflow, or execute commands.
  """
  def status_transition(%__MODULE__{} = activity, status) do
    from = activity.status || :planned
    to = required_activity_status_atom!(status)
    {safe_to_apply?, requires_review?, reason} = status_transition_review(from, to)

    %{
      "model" => "typed_activity_status_transition_validation",
      "field" => "status",
      "from" => Atom.to_string(from),
      "to" => Atom.to_string(to),
      "from_category" => lifecycle_status_category(from),
      "to_category" => lifecycle_status_category(to),
      "safe_to_apply" => safe_to_apply?,
      "requires_operator_review" => requires_review?,
      "operator_action_reason" => reason,
      "assumptions" => %{
        "execution_boundary" => "artifact_only_no_schedule_mutation",
        "operator_authority" => "not_granted_by_transition_validation"
      }
    }
  end

  @doc """
  Returns a copy of an activity with a validated, safe lifecycle status transition.

  Use `put_status!/2` when a caller only needs value normalization. This helper
  additionally prevents automatic regressions from terminal, executed, invalid,
  or policy-blocked lifecycle states.
  """
  def transition_status!(%__MODULE__{} = activity, status) do
    transition = status_transition(activity, status)

    if transition["safe_to_apply"] do
      put_status!(activity, status)
    else
      raise ArgumentError,
            "unsafe lifecycle status transition #{transition["from"]} -> #{transition["to"]}: #{transition["operator_action_reason"]}"
    end
  end

  @doc """
  Summarizes explicit state and resource preconditions carried by an activity.

  The report is artifact state only. It does not mutate schedules, reserve
  resources, approve workflow, or execute commands.
  """
  def precondition_summary(%__MODULE__{} = activity) do
    PreconditionSummary.build(activity, @unit_interval_fields)
  end

  @doc """
  Returns a copy of an activity with a validated approval status.
  """
  def put_approval_status!(%__MODULE__{} = activity, approval_status) do
    Map.put(
      activity,
      :approval_status,
      required_approval_status_atom!(approval_status)
    )
  end

  @doc """
  Describes whether an approval-status transition is safe to apply automatically.

  The result is artifact state only. It does not grant operator authority,
  execute commands, or mutate schedules.
  """
  def approval_transition(%__MODULE__{} = activity, approval_status) do
    from = activity.approval_status || :not_required
    to = required_approval_status_atom!(approval_status)
    {safe_to_apply?, requires_review?, reason} = approval_transition_review(from, to)

    %{
      "model" => "typed_activity_approval_transition_validation",
      "field" => "approval_status",
      "from" => Atom.to_string(from),
      "to" => Atom.to_string(to),
      "from_category" => approval_status_category(from),
      "to_category" => approval_status_category(to),
      "safe_to_apply" => safe_to_apply?,
      "requires_operator_review" => requires_review?,
      "operator_action_reason" => reason,
      "assumptions" => %{
        "execution_boundary" => "artifact_only_no_schedule_mutation",
        "operator_authority" => "not_granted_by_transition_validation"
      }
    }
  end

  @doc """
  Returns a copy of an activity with a validated, safe approval-status transition.

  Use `put_approval_status!/2` when a caller only needs value normalization.
  This helper prevents automatic approval grants or clearing blocked, rejected,
  or locked approval states without explicit operator authority.
  """
  def transition_approval_status!(%__MODULE__{} = activity, approval_status) do
    transition = approval_transition(activity, approval_status)

    if transition["safe_to_apply"] do
      put_approval_status!(activity, approval_status)
    else
      raise ArgumentError,
            "unsafe approval status transition #{transition["from"]} -> #{transition["to"]}: #{transition["operator_action_reason"]}"
    end
  end

  @doc """
  Applies a normalized lifecycle event to an activity.

  This is artifact state only; it does not mutate schedules, approve external
  workflow, or execute commands.
  """
  def apply_lifecycle_event!(%__MODULE__{} = activity, event) do
    case lifecycle_event!(event) do
      :approve -> approve!(activity)
      :reject -> reject!(activity)
      :lock -> lock!(activity)
      :start_execution -> start_execution!(activity)
      :record_execution -> record_execution!(activity)
      :record_completion -> record_completion!(activity)
      :record_partial -> record_partial!(activity)
      :record_failure -> record_failure!(activity)
      :record_miss -> record_miss!(activity)
      :delay -> delay!(activity)
      :cancel -> cancel!(activity)
    end
  end

  @doc """
  Marks an activity approved without mutating schedules or executing work.
  """
  def approve!(%__MODULE__{} = activity) do
    activity
    |> put_approval_status!(:approved)
    |> maybe_put_status_unless_preserved(:approved)
  end

  @doc """
  Marks an activity rejected for operator review/audit.
  """
  def reject!(%__MODULE__{} = activity) do
    put_approval_status!(activity, :rejected)
  end

  @doc """
  Locks an activity so downstream planners can preserve it.
  """
  def lock!(%__MODULE__{} = activity) do
    activity
    |> put_approval_status!(:locked)
    |> Map.put(:locked?, true)
    |> maybe_put_status_unless_preserved(:locked)
  end

  defp maybe_put_status_unless_preserved(%__MODULE__{} = activity, status) do
    if activity.status in Lifecycle.status_preserving() do
      activity
    else
      put_status!(activity, status)
    end
  end

  @doc """
  Records that an activity has entered execution.
  """
  def start_execution!(%__MODULE__{} = activity) do
    put_status!(activity, :executing)
  end

  @doc """
  Records that an activity has executed. This is artifact state only; it does not
  execute commands or mutate provider schedules.
  """
  def record_execution!(%__MODULE__{} = activity) do
    put_status!(activity, :executed)
  end

  @doc """
  Records that an activity completed successfully.
  """
  def record_completion!(%__MODULE__{} = activity) do
    put_status!(activity, :completed)
  end

  @doc """
  Records that an activity partially completed.
  """
  def record_partial!(%__MODULE__{} = activity) do
    put_status!(activity, :partial)
  end

  @doc """
  Records that an activity failed.
  """
  def record_failure!(%__MODULE__{} = activity) do
    put_status!(activity, :failed)
  end

  @doc """
  Records that an activity was missed.
  """
  def record_miss!(%__MODULE__{} = activity) do
    put_status!(activity, :missed)
  end

  @doc """
  Records that an activity was delayed.
  """
  def delay!(%__MODULE__{} = activity) do
    put_status!(activity, :delayed)
  end

  @doc """
  Records that an activity has been canceled.
  """
  def cancel!(%__MODULE__{} = activity) do
    put_status!(activity, :canceled)
  end

  defp status_transition_review(status, status),
    do: Lifecycle.status_review(status, status, Lifecycle.status_preserving())

  defp status_transition_review(from, to),
    do: Lifecycle.status_review(from, to, Lifecycle.status_preserving())

  defp lifecycle_status_category(status),
    do:
      Lifecycle.status_category(
        status,
        Lifecycle.status_preserving(),
        Lifecycle.activity_statuses()
      )

  defp approval_transition_review(from, to),
    do: Lifecycle.approval_review(from, to)

  defp approval_status_category(status),
    do: Lifecycle.approval_category(status)

  defp lifecycle_event!(event),
    do: Lifecycle.event!(event, Lifecycle.event_aliases(), Lifecycle.events())

  def coast!(id, start_s, end_s, opts \\ []) do
    interval_activity!(id, :coast, start_s, end_s, opts)
  end

  def observe!(id, start_s, end_s, target_id, opts \\ []) do
    id
    |> interval_activity!(:observe, start_s, end_s, opts)
    |> Map.put(:target_id, required_identifier!(target_id, "target_id"))
  end

  def downlink!(id, start_s, end_s, ground_station_id, opts \\ []) do
    id
    |> interval_activity!(:downlink, start_s, end_s, opts)
    |> Map.put(:ground_station_id, required_identifier!(ground_station_id, "ground_station_id"))
    |> Map.put(:direction, :downlink)
  end

  def slew!(id, start_s, end_s, opts \\ []) do
    interval_activity!(id, :slew, start_s, end_s, opts)
  end

  def attitude!(id, start_s, end_s, opts \\ []) do
    interval_activity!(id, :attitude, start_s, end_s, opts)
  end

  def command!(id, start_s, end_s, opts \\ []) do
    id
    |> interval_activity!(:command, start_s, end_s, opts)
    |> Map.put(:direction, Keyword.get(opts, :direction, :command) |> contact_direction!())
    |> maybe_put_ground_station(opts)
  end

  def tracking!(id, start_s, end_s, ground_station_id, opts \\ []) do
    id
    |> interval_activity!(:tracking, start_s, end_s, opts)
    |> Map.put(:ground_station_id, required_identifier!(ground_station_id, "ground_station_id"))
    |> Map.put(:direction, :tracking)
  end

  def health_check!(id, start_s, end_s, opts \\ []) do
    id
    |> interval_activity!(:health_check, start_s, end_s, opts)
    |> Map.put(
      :direction,
      Keyword.get(opts, :direction, :health_check) |> health_check_direction!()
    )
    |> maybe_put_ground_station(opts)
  end

  def planned_contact!(id, start_s, end_s, ground_station_id, direction, opts \\ []) do
    id
    |> interval_activity!(:planned_contact, start_s, end_s, opts)
    |> Map.put(:ground_station_id, required_identifier!(ground_station_id, "ground_station_id"))
    |> Map.put(:direction, contact_direction!(direction))
  end

  def impulsive_burn!(id, epoch_s, delta_v_km_s, opts \\ []) do
    metadata = Keyword.get(opts, :metadata, %{})
    allow_overlap? = Keyword.get(opts, :allow_overlap?, false)
    frame = Keyword.get(opts, :frame)
    common = common_fields!(opts)

    cond do
      invalid_identifier?(id) ->
        raise ArgumentError, "activity id is required"

      not non_negative_number?(epoch_s) ->
        raise ArgumentError, "epoch_s must be non-negative seconds"

      not Vector3.valid?(delta_v_km_s) ->
        raise ArgumentError, "delta_v_km_s must be a numeric {x, y, z} tuple"

      not (is_nil(frame) or match?(%Frame{}, frame)) ->
        raise ArgumentError, "frame must be nil or an OrbitalDynamics.Frame"

      not is_map(metadata) ->
        raise ArgumentError, "metadata must be a map"

      not is_boolean(allow_overlap?) ->
        raise ArgumentError, "allow_overlap? must be a boolean"

      true ->
        struct!(
          __MODULE__,
          Map.merge(common, %{
            id: id,
            type: :impulsive_burn,
            epoch_s: epoch_s,
            delta_v_km_s: delta_v_km_s,
            frame: frame,
            metadata: metadata,
            allow_overlap?: allow_overlap?
          })
        )
    end
  end

  def interval(%__MODULE__{type: :impulsive_burn, epoch_s: epoch_s}), do: {epoch_s, epoch_s}
  def interval(%__MODULE__{start_s: start_s, end_s: end_s}), do: {start_s, end_s}

  @doc """
  Builds a typed activity from an atom-keyed or string-keyed activity map.

  This is the JSON/artifact ingress companion to the constructor helpers. It
  accepts the local `start_s`/`end_s` fields emitted by `to_map/1` and the
  artifact-style `starts_at_s`/`ends_at_s` aliases used by planner reports.
  """
  def from_map!(%__MODULE__{} = activity), do: activity

  def from_map!(%{} = source) do
    type = required_enum_atom!(activity_type_field(source), @activity_types, "type")
    id = required_identifier!(field(source, :id), "activity id")
    opts = common_opts_from_map!(source)

    case type do
      :coast ->
        coast!(id, interval_start!(source), interval_end!(source), opts)

      :observe ->
        observe!(
          id,
          interval_start!(source),
          interval_end!(source),
          target_id_field(source),
          opts
        )

      :downlink ->
        downlink!(
          id,
          interval_start!(source),
          interval_end!(source),
          ground_station_id_field(source),
          opts
        )

      :slew ->
        slew!(id, interval_start!(source), interval_end!(source), opts)

      :attitude ->
        attitude!(id, interval_start!(source), interval_end!(source), opts)

      :command ->
        command!(id, interval_start!(source), interval_end!(source), opts)

      :tracking ->
        tracking!(
          id,
          interval_start!(source),
          interval_end!(source),
          ground_station_id_field(source),
          opts
        )

      :health_check ->
        health_check!(id, interval_start!(source), interval_end!(source), opts)

      :planned_contact ->
        if Keyword.get(opts, :direction) == :health_check do
          health_check!(id, interval_start!(source), interval_end!(source), opts)
        else
          planned_contact!(
            id,
            interval_start!(source),
            interval_end!(source),
            ground_station_id_field(source),
            field(source, :direction),
            opts
          )
        end

      :impulsive_burn ->
        impulsive_burn!(
          id,
          required_number!(field(source, :epoch_s), "epoch_s"),
          delta_v!(field(source, :delta_v_km_s)),
          Keyword.put(opts, :frame, frame_from_input!(field(source, :frame)))
        )
    end
  end

  def from_map!(_source), do: raise(ArgumentError, "activity must be a map")

  @doc """
  Compatibility accessor: reads an activity field by its old flat name.

  Core fields and facet fields (canonical or collapsed synonym) are resolved; an
  unknown name raises `KeyError`, like struct access.
  """
  def get(%__MODULE__{} = activity, field) when is_atom(field) do
    case Facets.locate(field) do
      nil -> Map.fetch!(activity, field)
      {facet, name} -> activity |> Map.fetch!(facet) |> Map.fetch!(name)
    end
  end

  @doc """
  Compatibility updater: sets an activity field by its old flat name. The value is
  stored as given (use the constructors or `from_map!/1` for validation).
  """
  def put(%__MODULE__{} = activity, field, value) when is_atom(field) do
    case Facets.locate(field) do
      nil ->
        Map.replace!(activity, field, value)

      {facet, name} ->
        Map.update!(activity, facet, fn struct -> Map.replace!(struct, name, value) end)
    end
  end

  @core_map_keys [
    :id,
    :type,
    :timeline_id,
    :scenario_id,
    :spacecraft_id,
    :start_s,
    :end_s,
    :epoch_s,
    :delta_v_km_s,
    :target_id,
    :ground_station_id,
    :direction,
    :status,
    :approval_status,
    :dependencies,
    :dependency_activity_ids,
    :dependency_timeline_ids,
    :exclusive_with_activity_ids,
    :exclusive_with_timeline_ids,
    :exclusivity_group,
    :source_window_id,
    :source_window_type,
    :source_window,
    :cadence_import,
    :execution_uncertainty,
    :provenance,
    :metadata,
    :allow_overlap?
  ]

  @doc """
  Flat atom-keyed activity map (the compatibility codec): core fields plus every set
  facet field under its canonical name. `nil` values and empty facet lists are omitted.
  """
  def to_map(%__MODULE__{} = activity) do
    core =
      activity
      |> Map.take(@core_map_keys)
      |> Map.put(:frame, frame_name(activity.frame))
      |> Map.put(:locked, activity.locked?)
      |> Enum.reject(fn {_key, value} -> is_nil(value) end)
      |> Map.new()

    Enum.reduce(@facet_keys, core, fn facet, flat ->
      Map.merge(flat, Facets.to_flat(facet, Map.fetch!(activity, facet)))
    end)
  end

  @doc """
  Returns a string-keyed activity map for JSON-facing artifacts.
  """
  def to_artifact_map(%__MODULE__{} = activity) do
    activity
    |> to_map()
    |> Map.new(fn {key, value} -> {Atom.to_string(key), artifact_value(value)} end)
  end

  defp interval_activity!(id, type, start_s, end_s, opts) when type in @activity_types do
    metadata = Keyword.get(opts, :metadata, %{})
    allow_overlap? = Keyword.get(opts, :allow_overlap?, false)
    common = common_fields!(opts)

    cond do
      invalid_identifier?(id) ->
        raise ArgumentError, "activity id is required"

      not non_negative_number?(start_s) ->
        raise ArgumentError, "start_s must be non-negative seconds"

      not non_negative_number?(end_s) or end_s <= start_s ->
        raise ArgumentError, "end_s must be greater than start_s"

      not is_map(metadata) ->
        raise ArgumentError, "metadata must be a map"

      not is_boolean(allow_overlap?) ->
        raise ArgumentError, "allow_overlap? must be a boolean"

      true ->
        struct!(
          __MODULE__,
          Map.merge(common, %{
            id: id,
            type: type,
            start_s: start_s,
            end_s: end_s,
            metadata: metadata,
            allow_overlap?: allow_overlap?
          })
        )
    end
  end

  # Core fields are validated here; every facet is built by the `Facets` engine.
  defp common_fields!(opts) do
    status = optional_activity_status_atom!(Keyword.get(opts, :status, :planned))

    approval_status =
      optional_approval_status_atom!(Keyword.get(opts, :approval_status, :not_required))

    source_window = Keyword.get(opts, :source_window)

    dependencies =
      Keyword.get(opts, :dependencies, Keyword.get(opts, :dependency_activity_ids, []))

    dependency_activity_ids =
      if Keyword.has_key?(opts, :dependency_activity_ids) do
        id_list_input!(
          Keyword.get(opts, :dependency_activity_ids),
          "dependency_activity_ids",
          "activity ids"
        )
      else
        dependency_activity_ids(dependencies_input!(dependencies, "dependencies", "activity ids"))
      end

    exclusive_with_activity_ids =
      if Keyword.has_key?(opts, :exclusive_with_activity_ids) do
        id_list_input!(
          Keyword.get(opts, :exclusive_with_activity_ids),
          "exclusive_with_activity_ids",
          "activity ids"
        )
      else
        dependency_activity_ids(
          dependencies_input!(
            Keyword.get(opts, :exclusive_with, []),
            "exclusive_with_activity_ids",
            "activity ids"
          )
        )
      end

    core = %{
      status: status,
      approval_status: approval_status,
      locked?: Keyword.get(opts, :locked?, false),
      timeline_id: Keyword.get(opts, :timeline_id),
      scenario_id: Keyword.get(opts, :scenario_id),
      spacecraft_id: Keyword.get(opts, :spacecraft_id),
      dependencies: dependencies_input!(dependencies, "dependencies", "activity ids"),
      dependency_activity_ids: dependency_activity_ids,
      dependency_timeline_ids:
        id_list_input!(
          Keyword.get(opts, :dependency_timeline_ids, []),
          "dependency_timeline_ids",
          "timeline ids"
        ),
      exclusive_with_activity_ids: exclusive_with_activity_ids,
      exclusive_with_timeline_ids:
        id_list_input!(
          Keyword.get(opts, :exclusive_with_timeline_ids, []),
          "exclusive_with_timeline_ids",
          "timeline ids"
        ),
      exclusivity_group: Keyword.get(opts, :exclusivity_group),
      source_window: source_window,
      source_window_id:
        Keyword.get(opts, :source_window_id, nested_source_window_id(source_window)),
      source_window_type:
        Keyword.get(opts, :source_window_type, nested_source_window_type(source_window)),
      cadence_import: opts |> Keyword.get(:cadence_import) |> normalize_cadence_import(),
      execution_uncertainty: Keyword.get(opts, :execution_uncertainty),
      provenance: Keyword.get(opts, :provenance, %{})
    }

    validate_core!(core)

    Map.merge(core, Map.new(@facet_keys, &{&1, Facets.build!(&1, opts)}))
  end

  @identifier_fields ~w(timeline_id scenario_id spacecraft_id exclusivity_group source_window_id source_window_type)a

  defp validate_core!(core) do
    cond do
      core.status not in Lifecycle.activity_statuses() ->
        raise ArgumentError, "status must be one of #{inspect(Lifecycle.activity_statuses())}"

      core.approval_status not in Lifecycle.approval_statuses() ->
        raise ArgumentError,
              "approval_status must be one of #{inspect(Lifecycle.approval_statuses())}"

      not is_boolean(core.locked?) ->
        raise ArgumentError, "locked? must be a boolean"

      not is_map(core.provenance) ->
        raise ArgumentError, "provenance must be a map"

      field =
          Enum.find(
            [:source_window, :cadence_import, :execution_uncertainty],
            &(not (is_nil(Map.fetch!(core, &1)) or is_map(Map.fetch!(core, &1))))
          ) ->
        raise ArgumentError, "#{field} must be nil or a map"

      field = Enum.find(@identifier_fields, &(Map.fetch!(core, &1) == "")) ->
        raise ArgumentError, "#{field} must be nil or an identifier"

      true ->
        :ok
    end
  end

  # Decodes a loose atom- or string-keyed map into constructor options: core fields
  # here, facet fields through the `Facets` table.
  defp common_opts_from_map!(source) do
    core =
      []
      |> maybe_put_opt(:status, optional_activity_status_atom!(field(source, :status)))
      |> maybe_put_opt(
        :approval_status,
        optional_approval_status_atom!(field(source, :approval_status))
      )
      |> maybe_put_opt(
        :locked?,
        optional_boolean!(first_present_field(source, [:locked, :locked?]))
      )
      |> maybe_put_opt(
        :timeline_id,
        optional_identifier!(first_present_field(source, [:timeline_id, :persistent_id]))
      )
      |> maybe_put_opt(:scenario_id, optional_identifier!(field(source, :scenario_id)))
      |> maybe_put_opt(:spacecraft_id, optional_identifier!(spacecraft_id_field(source)))
      |> maybe_put_opt(:dependencies, optional_dependencies!(field(source, :dependencies)))
      |> maybe_put_id_list(
        source,
        :dependency_activity_ids,
        [:dependency_activity_ids, :depends_on_activity_ids],
        "activity ids"
      )
      |> maybe_put_id_list(
        source,
        :dependency_timeline_ids,
        [:dependency_timeline_ids, :depends_on_timeline_ids],
        "timeline ids"
      )
      |> maybe_put_id_list(
        source,
        :exclusive_with_activity_ids,
        [:exclusive_with_activity_ids, :exclusive_with],
        "activity ids"
      )
      |> maybe_put_id_list(
        source,
        :exclusive_with_timeline_ids,
        [:exclusive_with_timeline_ids],
        "timeline ids"
      )
      |> maybe_put_opt(
        :exclusivity_group,
        optional_identifier!(field(source, :exclusivity_group))
      )
      |> maybe_put_opt(:source_window_id, optional_identifier!(field(source, :source_window_id)))
      |> maybe_put_opt(
        :source_window_type,
        optional_identifier!(
          first_present_field(source, [:source_window_type, :source_window_kind])
        )
      )
      |> maybe_put_opt(:source_window, optional_map!(field(source, :source_window)))
      |> maybe_put_opt(:cadence_import, optional_cadence_import!(field(source, :cadence_import)))
      |> maybe_put_opt(
        :execution_uncertainty,
        optional_execution_uncertainty!(field(source, :execution_uncertainty))
      )
      |> maybe_put_opt(:provenance, optional_map!(field(source, :provenance)))
      |> maybe_put_opt(:metadata, optional_map!(field(source, :metadata)))
      |> maybe_put_opt(:allow_overlap?, optional_boolean!(field(source, :allow_overlap?)))
      |> maybe_put_opt(:ground_station_id, optional_identifier!(ground_station_id_field(source)))
      |> maybe_put_opt(:direction, optional_direction!(field(source, :direction)))

    Enum.reduce(@facet_keys, core, &(Facets.decode!(&1, source) ++ &2))
  end

  defp maybe_put_id_list(opts, source, key, names, description) do
    maybe_put_opt(
      opts,
      key,
      optional_id_list!(first_present_field(source, names), Atom.to_string(key), description)
    )
  end

  defp maybe_put_opt(opts, _key, nil), do: opts
  defp maybe_put_opt(opts, key, value), do: Keyword.put(opts, key, value)

  defp first_present_field(source, keys) do
    Enum.find_value(keys, fn key ->
      value = field(source, key)
      if is_nil(value), do: nil, else: {key, value}
    end)
    |> case do
      nil -> nil
      {_key, value} -> value
    end
  end

  defp target_id_field(source) do
    field(source, :target_id) ||
      nested_identity_field(source, [:target], [:target_id, :id])
  end

  defp ground_station_id_field(source) do
    field(source, :ground_station_id) ||
      field(source, :station_id) ||
      nested_identity_field(source, [:ground_station], [:ground_station_id, :station_id, :id]) ||
      nested_identity_field(source, [:station], [:ground_station_id, :station_id, :id])
  end

  defp spacecraft_id_field(source) do
    field(source, :spacecraft_id) ||
      field(source, :satellite_id) ||
      nested_identity_field(source, [:spacecraft], [:spacecraft_id, :satellite_id, :id]) ||
      nested_identity_field(source, [:satellite], [:spacecraft_id, :satellite_id, :id])
  end

  defp nested_identity_field(source, object_keys, identity_keys) do
    object_keys
    |> Enum.find_value(&field(source, &1))
    |> case do
      %{} = object -> first_present_field(object, identity_keys)
      _value -> nil
    end
  end

  defp interval_start!(source) do
    source
    |> field(:start_s)
    |> case do
      nil -> field(source, :starts_at_s)
      value -> value
    end
    |> required_number!("start_s")
  end

  defp interval_end!(source) do
    source
    |> field(:end_s)
    |> case do
      nil -> field(source, :ends_at_s)
      value -> value
    end
    |> required_number!("end_s")
  end

  defp required_number!(value, _field) when is_integer(value) or is_float(value), do: value

  defp required_number!(value, field) when is_binary(value) do
    case Encoding.numeric_or_nil(value) do
      nil -> required_number!(:invalid_number, field)
      number -> number
    end
  end

  defp required_number!(_value, field), do: raise(ArgumentError, "#{field} must be a number")

  defp required_enum_atom!(value, allowed, field) do
    case optional_enum_atom!(value, allowed, field) do
      nil -> raise ArgumentError, "#{field} is required"
      atom -> atom
    end
  end

  defp optional_enum_atom!(nil, _allowed, _field), do: nil

  defp optional_enum_atom!(value, allowed, field) when is_atom(value) do
    if value in allowed do
      value
    else
      raise ArgumentError, "#{field} must be one of #{inspect(allowed)}"
    end
  end

  defp optional_enum_atom!(value, allowed, field) when is_binary(value) do
    case exact_enum_atom(value, allowed) do
      nil -> raise ArgumentError, "#{field} must be one of #{inspect(allowed)}"
      atom -> atom
    end
  end

  defp optional_enum_atom!(_value, allowed, field),
    do: raise(ArgumentError, "#{field} must be one of #{inspect(allowed)}")

  defp required_activity_status_atom!(value) do
    case optional_activity_status_atom!(value) do
      nil -> raise ArgumentError, "status is required"
      atom -> atom
    end
  end

  defp optional_activity_status_atom!(nil), do: nil

  defp optional_activity_status_atom!(value) when is_binary(value) do
    normalized = normalized_token(value)

    cond do
      atom = exact_enum_atom(normalized, Lifecycle.activity_statuses()) ->
        atom

      Map.has_key?(Lifecycle.activity_status_aliases(), normalized) ->
        Map.fetch!(Lifecycle.activity_status_aliases(), normalized)

      true ->
        raise ArgumentError, "status must be one of #{inspect(Lifecycle.activity_statuses())}"
    end
  end

  defp optional_activity_status_atom!(value) when is_atom(value) do
    value
    |> Atom.to_string()
    |> optional_activity_status_atom!()
  end

  defp optional_activity_status_atom!(_value),
    do: raise(ArgumentError, "status must be one of #{inspect(Lifecycle.activity_statuses())}")

  defp required_approval_status_atom!(value) do
    case optional_approval_status_atom!(value) do
      nil -> raise ArgumentError, "approval_status is required"
      atom -> atom
    end
  end

  defp optional_approval_status_atom!(nil), do: nil

  defp optional_approval_status_atom!(value) when is_binary(value) do
    normalized = normalized_token(value)

    cond do
      atom = exact_enum_atom(normalized, Lifecycle.approval_statuses()) ->
        atom

      Map.has_key?(Lifecycle.approval_status_aliases(), normalized) ->
        Map.fetch!(Lifecycle.approval_status_aliases(), normalized)

      true ->
        raise ArgumentError,
              "approval_status must be one of #{inspect(Lifecycle.approval_statuses())}"
    end
  end

  defp optional_approval_status_atom!(value) when is_atom(value) do
    value
    |> Atom.to_string()
    |> optional_approval_status_atom!()
  end

  defp optional_approval_status_atom!(_value),
    do:
      raise(
        ArgumentError,
        "approval_status must be one of #{inspect(Lifecycle.approval_statuses())}"
      )

  defp exact_enum_atom(value, allowed) when is_binary(value) do
    Enum.find(allowed, &(Atom.to_string(&1) == value))
  end

  defp normalized_token(value) when is_binary(value) do
    value
    |> String.trim()
    |> String.downcase()
    |> String.replace(~r/[\s-]+/, "_")
  end

  defp optional_boolean!(value), do: ScalarInput.optional_boolean!(value)

  defp optional_direction!(nil), do: nil
  defp optional_direction!(direction), do: contact_direction!(direction)

  defp optional_dependencies!(dependencies),
    do: IdentifierInput.optional_dependencies!(dependencies)

  defp optional_id_list!(values, field, description),
    do: IdentifierInput.optional_id_list!(values, field, description)

  defp optional_identifier!(value), do: IdentifierInput.optional_identifier!(value)

  defp optional_map!(value), do: CollectionInput.optional_map!(value)

  defp optional_cadence_import!(nil), do: nil

  defp optional_cadence_import!(value) when is_map(value), do: normalize_cadence_import(value)

  defp optional_cadence_import!(_value), do: raise(ArgumentError, "map fields must be maps")

  defp optional_execution_uncertainty!(value), do: ExecutionUncertaintyInput.optional!(value)
  defp delta_v!(value), do: ExecutionUncertaintyInput.delta_v!(value)
  defp frame_from_input!(nil), do: nil
  defp frame_from_input!(%Frame{} = frame), do: frame
  defp frame_from_input!(:eci_j2000), do: Frame.earth_inertial_j2000()
  defp frame_from_input!("eci_j2000"), do: Frame.earth_inertial_j2000()

  defp frame_from_input!(_frame),
    do: raise(ArgumentError, "frame must be nil, eci_j2000, or an OrbitalDynamics.Frame")

  defp activity_type_field(source) do
    case field(source, :type) do
      nil -> field(source, :activity_type)
      type -> type
    end
  end

  defp field(map, key) when is_atom(key) do
    case Map.fetch(map, key) do
      {:ok, nil} -> Map.get(map, Atom.to_string(key))
      {:ok, value} -> value
      :error -> Map.get(map, Atom.to_string(key))
    end
  end

  defp artifact_value(value) when is_boolean(value) or is_nil(value), do: value
  defp artifact_value(value) when is_atom(value), do: Atom.to_string(value)

  defp artifact_value(%Frame{} = frame), do: frame_name(frame) |> artifact_value()

  defp artifact_value(%{} = map) do
    Map.new(map, fn {key, value} ->
      key =
        if is_atom(key) do
          Atom.to_string(key)
        else
          key
        end

      {key, artifact_value(value)}
    end)
  end

  defp artifact_value(values) when is_list(values), do: Enum.map(values, &artifact_value/1)
  defp artifact_value({x, y, z}), do: [artifact_value(x), artifact_value(y), artifact_value(z)]
  defp artifact_value(value), do: value

  defp maybe_put_ground_station(activity, opts) do
    case Keyword.get(opts, :ground_station_id) do
      nil ->
        activity

      ground_station_id ->
        Map.put(
          activity,
          :ground_station_id,
          required_identifier!(ground_station_id, "ground_station_id")
        )
    end
  end

  defp contact_direction!(direction) when direction in @contact_directions, do: direction

  defp contact_direction!(direction) when is_binary(direction) do
    normalized =
      direction
      |> String.trim()
      |> String.downcase()
      |> String.replace(~r/[\s-]+/, "_")

    aliased_direction =
      @contact_direction_aliases
      |> Map.get(normalized, normalized)
      |> to_string()

    case Enum.find(@contact_directions, &(Atom.to_string(&1) == aliased_direction)) do
      nil -> contact_direction!(nil)
      direction -> direction
    end
  end

  defp contact_direction!(_direction),
    do: raise(ArgumentError, "direction must be one of #{inspect(@contact_directions)}")

  defp health_check_direction!(direction) do
    case contact_direction!(direction) do
      :health_check ->
        :health_check

      _other ->
        raise ArgumentError, "health_check direction must be health_check"
    end
  end

  defp dependencies_input!(values, field, description),
    do: IdentifierInput.dependencies_input!(values, field, description)

  defp dependency_activity_ids(values),
    do: IdentifierInput.dependency_activity_ids(values)

  defp id_list_input!(values, field, description),
    do: IdentifierInput.id_list_input!(values, field, description)

  defp nested_source_window_id(%{} = source_window) do
    Map.get(source_window, :id) || Map.get(source_window, "id") ||
      Map.get(source_window, :window_id) ||
      Map.get(source_window, "window_id")
  end

  defp nested_source_window_id(_source_window), do: nil

  defp nested_source_window_type(%{} = source_window) do
    Map.get(source_window, :type) || Map.get(source_window, "type") ||
      Map.get(source_window, :kind) || Map.get(source_window, "kind") ||
      Map.get(source_window, :window_type) || Map.get(source_window, "window_type")
  end

  defp nested_source_window_type(_source_window), do: nil

  defp normalize_cadence_import(nil), do: nil

  defp normalize_cadence_import(%{} = cadence_import) do
    key_style = map_key_style(cadence_import)

    cadence_import
    |> Map.drop(cadence_import_alias_keys())
    |> put_cadence_import_value(
      key_style,
      :external_id,
      first_present_field(cadence_import, [
        :external_id,
        :id,
        :cadence_id,
        :external_ref,
        :external_reference
      ])
    )
    |> put_cadence_import_value(
      key_style,
      :activity_type,
      first_present_field(cadence_import, [
        :activity_type,
        :type,
        :import_type,
        :cadence_import_type
      ])
    )
    |> put_cadence_import_value(
      key_style,
      :schema_contract,
      first_present_field(cadence_import, [
        :schema_contract,
        :contract,
        :schema,
        :artifact_contract
      ])
    )
    |> put_cadence_import_value(
      key_style,
      :trust_boundary,
      first_present_field(cadence_import, [:trust_boundary])
    )
  end

  defp normalize_cadence_import(value), do: value

  defp cadence_import_alias_keys do
    [
      :external_id,
      "external_id",
      :id,
      "id",
      :cadence_id,
      "cadence_id",
      :external_ref,
      "external_ref",
      :external_reference,
      "external_reference",
      :activity_type,
      "activity_type",
      :type,
      "type",
      :import_type,
      "import_type",
      :cadence_import_type,
      "cadence_import_type",
      :schema_contract,
      "schema_contract",
      :contract,
      "contract",
      :schema,
      "schema",
      :artifact_contract,
      "artifact_contract",
      :trust_boundary,
      "trust_boundary"
    ]
  end

  defp map_key_style(map) do
    if Enum.any?(Map.keys(map), &is_atom/1), do: :atom, else: :string
  end

  defp put_cadence_import_value(map, _key_style, _key, value) when value in [nil, ""], do: map

  defp put_cadence_import_value(map, key_style, key, value) do
    Map.put(map, styled_key(key, key_style), value)
  end

  defp styled_key(key, :atom), do: key
  defp styled_key(key, :string), do: Atom.to_string(key)

  defp required_identifier!(value, field),
    do: IdentifierInput.required_identifier!(value, field)

  defp frame_name(nil), do: nil
  defp frame_name(%Frame{} = frame), do: frame.name

  defp invalid_identifier?(value), do: IdentifierInput.invalid_identifier?(value)
  defp non_negative_number?(value), do: (is_integer(value) or is_float(value)) and value >= 0
end
