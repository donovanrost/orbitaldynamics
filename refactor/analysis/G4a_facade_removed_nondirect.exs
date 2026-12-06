# G4a: removed facade functions that are NOT a pure argument-forwarding delegation.
#
#     {old_fun, arity} => original definition source (all clauses of that function)
#
# G4b retargets these by hand: read the source, call the package API(s) it composes, and keep the
# test intent. Until then the callers use OrbitalDynamics.FacadeCompat (test/support).
%{
  # {:access_windows, 2}
  {:access_windows, 2} =>
    "  def access_windows(trajectory, ground_station, opts \\\\ []) do\n    Orbital.Events.Events.Products.access(\n      trajectory,\n      Keyword.put(opts, :ground_station, ground_station)\n    )\n  end",
  # {:access_windows, 3}
  {:access_windows, 3} =>
    "  def access_windows(trajectory, ground_station, opts \\\\ []) do\n    Orbital.Events.Events.Products.access(\n      trajectory,\n      Keyword.put(opts, :ground_station, ground_station)\n    )\n  end",
  # {:activity_from_template, 1}
  {:activity_from_template, 1} =>
    "  def activity_from_template(template_or_id, fields \\\\ %{})\n  def activity_from_template(template_or_id, fields) when is_map(fields) do\n    ActivityTemplateCatalog.activity(template_or_id, fields)\n  end\n  def activity_from_template(_template_or_id, _fields),\n    do: {:error, %{reason: \"invalid_activity_template_fields\"}}",
  # {:activity_from_template, 2}
  {:activity_from_template, 2} =>
    "  def activity_from_template(template_or_id, fields \\\\ %{})\n  def activity_from_template(template_or_id, fields) when is_map(fields) do\n    ActivityTemplateCatalog.activity(template_or_id, fields)\n  end\n  def activity_from_template(_template_or_id, _fields),\n    do: {:error, %{reason: \"invalid_activity_template_fields\"}}",
  # {:activity_template, 1}
  {:activity_template, 1} =>
    "  def activity_template(id_or_activity_type) when is_binary(id_or_activity_type) do\n    ActivityTemplateCatalog.template(id_or_activity_type)\n  end\n  def activity_template(_id_or_activity_type), do: :error",
  # {:analyze_study, 1}
  {:analyze_study, 1} =>
    "  def analyze_study(%Study{} = study, opts \\\\ []) do\n    runner_opts =\n      [\n        propagator: study.propagator,\n        propagator_opts: study.propagator_opts\n      ]\n      |> Keyword.merge(opts)\n\n    ScenarioRunner.run(study.scenarios, runner_opts)\n  end",
  # {:analyze_study, 2}
  {:analyze_study, 2} =>
    "  def analyze_study(%Study{} = study, opts \\\\ []) do\n    runner_opts =\n      [\n        propagator: study.propagator,\n        propagator_opts: study.propagator_opts\n      ]\n      |> Keyword.merge(opts)\n\n    ScenarioRunner.run(study.scenarios, runner_opts)\n  end",
  # {:campaign_local_constraint_report, 3}
  {:campaign_local_constraint_report, 3} =>
    "  def campaign_local_constraint_report(\n        candidates,\n        timelines,\n        constraints,\n        resource_projection_report \\\\ nil,\n        link_capacity_report \\\\ nil,\n        opts \\\\ []\n      ) do\n    CampaignLocal.report(\n      candidates,\n      timelines,\n      constraints,\n      resource_projection_report,\n      link_capacity_report,\n      opts\n    )\n  end",
  # {:campaign_local_constraint_report, 4}
  {:campaign_local_constraint_report, 4} =>
    "  def campaign_local_constraint_report(\n        candidates,\n        timelines,\n        constraints,\n        resource_projection_report \\\\ nil,\n        link_capacity_report \\\\ nil,\n        opts \\\\ []\n      ) do\n    CampaignLocal.report(\n      candidates,\n      timelines,\n      constraints,\n      resource_projection_report,\n      link_capacity_report,\n      opts\n    )\n  end",
  # {:command_window_report, 1}
  {:command_window_report, 1} =>
    "  def command_window_report(command_window_report) do\n    CommandWindow.report(command_window_report)\n  end\n  def command_window_report(activities, opts) do\n    CommandWindow.report(activities, opts)\n  end",
  # {:command_window_report, 2}
  {:command_window_report, 2} =>
    "  def command_window_report(command_window_report) do\n    CommandWindow.report(command_window_report)\n  end\n  def command_window_report(activities, opts) do\n    CommandWindow.report(activities, opts)\n  end",
  # {:contact_allocation_capacity_pack_summary, 1}
  {:contact_allocation_capacity_pack_summary, 1} =>
    "  def contact_allocation_capacity_pack_summary(contact_allocation_report) do\n    ContactAllocation.capacity_pack_summary(contact_allocation_report)\n  end\n  def contact_allocation_capacity_pack_summary(contact_allocation_report, opts)\n      when is_map(contact_allocation_report) and is_list(opts) do\n    ContactAllocation.capacity_pack_summary(contact_allocation_report, opts)\n  end\n  def contact_allocation_capacity_pack_summary(contacts, ground_network) do\n    ContactAllocation.capacity_pack_summary(contacts, ground_network, [])\n  end\n  def contact_allocation_capacity_pack_summary(contacts, ground_network, opts) do\n    ContactAllocation.capacity_pack_summary(contacts, ground_network, opts)\n  end",
  # {:contact_allocation_capacity_pack_summary, 2}
  {:contact_allocation_capacity_pack_summary, 2} =>
    "  def contact_allocation_capacity_pack_summary(contact_allocation_report) do\n    ContactAllocation.capacity_pack_summary(contact_allocation_report)\n  end\n  def contact_allocation_capacity_pack_summary(contact_allocation_report, opts)\n      when is_map(contact_allocation_report) and is_list(opts) do\n    ContactAllocation.capacity_pack_summary(contact_allocation_report, opts)\n  end\n  def contact_allocation_capacity_pack_summary(contacts, ground_network) do\n    ContactAllocation.capacity_pack_summary(contacts, ground_network, [])\n  end\n  def contact_allocation_capacity_pack_summary(contacts, ground_network, opts) do\n    ContactAllocation.capacity_pack_summary(contacts, ground_network, opts)\n  end",
  # {:contact_allocation_capacity_pack_summary, 3}
  {:contact_allocation_capacity_pack_summary, 3} =>
    "  def contact_allocation_capacity_pack_summary(contact_allocation_report) do\n    ContactAllocation.capacity_pack_summary(contact_allocation_report)\n  end\n  def contact_allocation_capacity_pack_summary(contact_allocation_report, opts)\n      when is_map(contact_allocation_report) and is_list(opts) do\n    ContactAllocation.capacity_pack_summary(contact_allocation_report, opts)\n  end\n  def contact_allocation_capacity_pack_summary(contacts, ground_network) do\n    ContactAllocation.capacity_pack_summary(contacts, ground_network, [])\n  end\n  def contact_allocation_capacity_pack_summary(contacts, ground_network, opts) do\n    ContactAllocation.capacity_pack_summary(contacts, ground_network, opts)\n  end",
  # {:contact_allocation_provider_reservation_request_summary, 1}
  {:contact_allocation_provider_reservation_request_summary, 1} =>
    "  def contact_allocation_provider_reservation_request_summary(contact_allocation_report) do\n    ContactAllocation.provider_reservation_request_summary(contact_allocation_report)\n  end\n  def contact_allocation_provider_reservation_request_summary(contact_allocation_report, opts)\n      when is_map(contact_allocation_report) and is_list(opts) do\n    ContactAllocation.provider_reservation_request_summary(contact_allocation_report, opts)\n  end\n  def contact_allocation_provider_reservation_request_summary(contacts, ground_network) do\n    ContactAllocation.provider_reservation_request_summary(contacts, ground_network, [])\n  end\n  def contact_allocation_provider_reservation_request_summary(contacts, ground_network, opts) do\n    ContactAllocation.provider_reservation_request_summary(contacts, ground_network, opts)\n  end",
  # {:contact_allocation_provider_reservation_request_summary, 2}
  {:contact_allocation_provider_reservation_request_summary, 2} =>
    "  def contact_allocation_provider_reservation_request_summary(contact_allocation_report) do\n    ContactAllocation.provider_reservation_request_summary(contact_allocation_report)\n  end\n  def contact_allocation_provider_reservation_request_summary(contact_allocation_report, opts)\n      when is_map(contact_allocation_report) and is_list(opts) do\n    ContactAllocation.provider_reservation_request_summary(contact_allocation_report, opts)\n  end\n  def contact_allocation_provider_reservation_request_summary(contacts, ground_network) do\n    ContactAllocation.provider_reservation_request_summary(contacts, ground_network, [])\n  end\n  def contact_allocation_provider_reservation_request_summary(contacts, ground_network, opts) do\n    ContactAllocation.provider_reservation_request_summary(contacts, ground_network, opts)\n  end",
  # {:contact_allocation_provider_reservation_request_summary, 3}
  {:contact_allocation_provider_reservation_request_summary, 3} =>
    "  def contact_allocation_provider_reservation_request_summary(contact_allocation_report) do\n    ContactAllocation.provider_reservation_request_summary(contact_allocation_report)\n  end\n  def contact_allocation_provider_reservation_request_summary(contact_allocation_report, opts)\n      when is_map(contact_allocation_report) and is_list(opts) do\n    ContactAllocation.provider_reservation_request_summary(contact_allocation_report, opts)\n  end\n  def contact_allocation_provider_reservation_request_summary(contacts, ground_network) do\n    ContactAllocation.provider_reservation_request_summary(contacts, ground_network, [])\n  end\n  def contact_allocation_provider_reservation_request_summary(contacts, ground_network, opts) do\n    ContactAllocation.provider_reservation_request_summary(contacts, ground_network, opts)\n  end",
  # {:contact_allocation_report, 1}
  {:contact_allocation_report, 1} =>
    "  def contact_allocation_report(contact_allocation_report) do\n    ContactAllocation.report(contact_allocation_report)\n  end\n  def contact_allocation_report(contacts, ground_network, opts \\\\ []) do\n    ContactAllocation.report(contacts, ground_network, opts)\n  end",
  # {:contact_allocation_report, 2}
  {:contact_allocation_report, 2} =>
    "  def contact_allocation_report(contact_allocation_report) do\n    ContactAllocation.report(contact_allocation_report)\n  end\n  def contact_allocation_report(contacts, ground_network, opts \\\\ []) do\n    ContactAllocation.report(contacts, ground_network, opts)\n  end",
  # {:contact_allocation_report, 3}
  {:contact_allocation_report, 3} =>
    "  def contact_allocation_report(contact_allocation_report) do\n    ContactAllocation.report(contact_allocation_report)\n  end\n  def contact_allocation_report(contacts, ground_network, opts \\\\ []) do\n    ContactAllocation.report(contacts, ground_network, opts)\n  end",
  # {:contact_allocation_reservation_conflict_summary, 1}
  {:contact_allocation_reservation_conflict_summary, 1} =>
    "  def contact_allocation_reservation_conflict_summary(contact_allocation_report) do\n    ContactAllocation.reservation_conflict_summary(contact_allocation_report)\n  end\n  def contact_allocation_reservation_conflict_summary(contact_allocation_report, opts)\n      when is_map(contact_allocation_report) and is_list(opts) do\n    ContactAllocation.reservation_conflict_summary(contact_allocation_report, opts)\n  end\n  def contact_allocation_reservation_conflict_summary(contacts, ground_network) do\n    ContactAllocation.reservation_conflict_summary(contacts, ground_network, [])\n  end\n  def contact_allocation_reservation_conflict_summary(contacts, ground_network, opts) do\n    ContactAllocation.reservation_conflict_summary(contacts, ground_network, opts)\n  end",
  # {:contact_allocation_reservation_conflict_summary, 2}
  {:contact_allocation_reservation_conflict_summary, 2} =>
    "  def contact_allocation_reservation_conflict_summary(contact_allocation_report) do\n    ContactAllocation.reservation_conflict_summary(contact_allocation_report)\n  end\n  def contact_allocation_reservation_conflict_summary(contact_allocation_report, opts)\n      when is_map(contact_allocation_report) and is_list(opts) do\n    ContactAllocation.reservation_conflict_summary(contact_allocation_report, opts)\n  end\n  def contact_allocation_reservation_conflict_summary(contacts, ground_network) do\n    ContactAllocation.reservation_conflict_summary(contacts, ground_network, [])\n  end\n  def contact_allocation_reservation_conflict_summary(contacts, ground_network, opts) do\n    ContactAllocation.reservation_conflict_summary(contacts, ground_network, opts)\n  end",
  # {:contact_allocation_reservation_conflict_summary, 3}
  {:contact_allocation_reservation_conflict_summary, 3} =>
    "  def contact_allocation_reservation_conflict_summary(contact_allocation_report) do\n    ContactAllocation.reservation_conflict_summary(contact_allocation_report)\n  end\n  def contact_allocation_reservation_conflict_summary(contact_allocation_report, opts)\n      when is_map(contact_allocation_report) and is_list(opts) do\n    ContactAllocation.reservation_conflict_summary(contact_allocation_report, opts)\n  end\n  def contact_allocation_reservation_conflict_summary(contacts, ground_network) do\n    ContactAllocation.reservation_conflict_summary(contacts, ground_network, [])\n  end\n  def contact_allocation_reservation_conflict_summary(contacts, ground_network, opts) do\n    ContactAllocation.reservation_conflict_summary(contacts, ground_network, opts)\n  end",
  # {:contact_allocation_station_pressure_summary, 1}
  {:contact_allocation_station_pressure_summary, 1} =>
    "  def contact_allocation_station_pressure_summary(contact_allocation_report) do\n    ContactAllocation.station_pressure_summary(contact_allocation_report)\n  end\n  def contact_allocation_station_pressure_summary(contact_allocation_report, opts)\n      when is_map(contact_allocation_report) and is_list(opts) do\n    ContactAllocation.station_pressure_summary(contact_allocation_report, opts)\n  end\n  def contact_allocation_station_pressure_summary(contacts, ground_network) do\n    ContactAllocation.station_pressure_summary(contacts, ground_network, [])\n  end\n  def contact_allocation_station_pressure_summary(contacts, ground_network, opts) do\n    ContactAllocation.station_pressure_summary(contacts, ground_network, opts)\n  end",
  # {:contact_allocation_station_pressure_summary, 2}
  {:contact_allocation_station_pressure_summary, 2} =>
    "  def contact_allocation_station_pressure_summary(contact_allocation_report) do\n    ContactAllocation.station_pressure_summary(contact_allocation_report)\n  end\n  def contact_allocation_station_pressure_summary(contact_allocation_report, opts)\n      when is_map(contact_allocation_report) and is_list(opts) do\n    ContactAllocation.station_pressure_summary(contact_allocation_report, opts)\n  end\n  def contact_allocation_station_pressure_summary(contacts, ground_network) do\n    ContactAllocation.station_pressure_summary(contacts, ground_network, [])\n  end\n  def contact_allocation_station_pressure_summary(contacts, ground_network, opts) do\n    ContactAllocation.station_pressure_summary(contacts, ground_network, opts)\n  end",
  # {:contact_allocation_station_pressure_summary, 3}
  {:contact_allocation_station_pressure_summary, 3} =>
    "  def contact_allocation_station_pressure_summary(contact_allocation_report) do\n    ContactAllocation.station_pressure_summary(contact_allocation_report)\n  end\n  def contact_allocation_station_pressure_summary(contact_allocation_report, opts)\n      when is_map(contact_allocation_report) and is_list(opts) do\n    ContactAllocation.station_pressure_summary(contact_allocation_report, opts)\n  end\n  def contact_allocation_station_pressure_summary(contacts, ground_network) do\n    ContactAllocation.station_pressure_summary(contacts, ground_network, [])\n  end\n  def contact_allocation_station_pressure_summary(contacts, ground_network, opts) do\n    ContactAllocation.station_pressure_summary(contacts, ground_network, opts)\n  end",
  # {:contact_allocation_summary, 1}
  {:contact_allocation_summary, 1} =>
    "  def contact_allocation_summary(contact_allocation_report) do\n    ContactAllocation.summary(contact_allocation_report)\n  end\n  def contact_allocation_summary(contact_allocation_report, opts)\n      when is_map(contact_allocation_report) and is_list(opts) do\n    ContactAllocation.summary(contact_allocation_report, opts)\n  end\n  def contact_allocation_summary(contacts, ground_network) do\n    ContactAllocation.summary(contacts, ground_network, [])\n  end\n  def contact_allocation_summary(contacts, ground_network, opts) do\n    ContactAllocation.summary(contacts, ground_network, opts)\n  end",
  # {:contact_allocation_summary, 2}
  {:contact_allocation_summary, 2} =>
    "  def contact_allocation_summary(contact_allocation_report) do\n    ContactAllocation.summary(contact_allocation_report)\n  end\n  def contact_allocation_summary(contact_allocation_report, opts)\n      when is_map(contact_allocation_report) and is_list(opts) do\n    ContactAllocation.summary(contact_allocation_report, opts)\n  end\n  def contact_allocation_summary(contacts, ground_network) do\n    ContactAllocation.summary(contacts, ground_network, [])\n  end\n  def contact_allocation_summary(contacts, ground_network, opts) do\n    ContactAllocation.summary(contacts, ground_network, opts)\n  end",
  # {:contact_allocation_summary, 3}
  {:contact_allocation_summary, 3} =>
    "  def contact_allocation_summary(contact_allocation_report) do\n    ContactAllocation.summary(contact_allocation_report)\n  end\n  def contact_allocation_summary(contact_allocation_report, opts)\n      when is_map(contact_allocation_report) and is_list(opts) do\n    ContactAllocation.summary(contact_allocation_report, opts)\n  end\n  def contact_allocation_summary(contacts, ground_network) do\n    ContactAllocation.summary(contacts, ground_network, [])\n  end\n  def contact_allocation_summary(contacts, ground_network, opts) do\n    ContactAllocation.summary(contacts, ground_network, opts)\n  end",
  # {:contact_contention_report, 1}
  {:contact_contention_report, 1} =>
    "  def contact_contention_report(contact_contention_report) do\n    ContactContention.report(contact_contention_report)\n  end\n  def contact_contention_report(contacts, opts) do\n    ContactContention.report(contacts, opts)\n  end",
  # {:contact_contention_report, 2}
  {:contact_contention_report, 2} =>
    "  def contact_contention_report(contact_contention_report) do\n    ContactContention.report(contact_contention_report)\n  end\n  def contact_contention_report(contacts, opts) do\n    ContactContention.report(contacts, opts)\n  end",
  # {:contact_contention_resolution_report, 1}
  {:contact_contention_resolution_report, 1} =>
    "  def contact_contention_resolution_report(contact_contention_resolution_report) do\n    ContactContention.resolution_report(contact_contention_resolution_report)\n  end\n  def contact_contention_resolution_report(contacts, contention_report, opts \\\\ []) do\n    ContactContention.resolution_report(contacts, contention_report, opts)\n  end",
  # {:contact_contention_resolution_report, 2}
  {:contact_contention_resolution_report, 2} =>
    "  def contact_contention_resolution_report(contact_contention_resolution_report) do\n    ContactContention.resolution_report(contact_contention_resolution_report)\n  end\n  def contact_contention_resolution_report(contacts, contention_report, opts \\\\ []) do\n    ContactContention.resolution_report(contacts, contention_report, opts)\n  end",
  # {:contact_contention_resolution_report, 3}
  {:contact_contention_resolution_report, 3} =>
    "  def contact_contention_resolution_report(contact_contention_resolution_report) do\n    ContactContention.resolution_report(contact_contention_resolution_report)\n  end\n  def contact_contention_resolution_report(contacts, contention_report, opts \\\\ []) do\n    ContactContention.resolution_report(contacts, contention_report, opts)\n  end",
  # {:contact_contention_resolution_summary, 1}
  {:contact_contention_resolution_summary, 1} =>
    "  def contact_contention_resolution_summary(contact_contention_resolution_report) do\n    ContactContention.resolution_summary(contact_contention_resolution_report)\n  end\n  def contact_contention_resolution_summary(contacts, contention_report, opts \\\\ []) do\n    ContactContention.resolution_summary(contacts, contention_report, opts)\n  end",
  # {:contact_contention_resolution_summary, 2}
  {:contact_contention_resolution_summary, 2} =>
    "  def contact_contention_resolution_summary(contact_contention_resolution_report) do\n    ContactContention.resolution_summary(contact_contention_resolution_report)\n  end\n  def contact_contention_resolution_summary(contacts, contention_report, opts \\\\ []) do\n    ContactContention.resolution_summary(contacts, contention_report, opts)\n  end",
  # {:contact_contention_resolution_summary, 3}
  {:contact_contention_resolution_summary, 3} =>
    "  def contact_contention_resolution_summary(contact_contention_resolution_report) do\n    ContactContention.resolution_summary(contact_contention_resolution_report)\n  end\n  def contact_contention_resolution_summary(contacts, contention_report, opts \\\\ []) do\n    ContactContention.resolution_summary(contacts, contention_report, opts)\n  end",
  # {:contact_filter_report, 1}
  {:contact_filter_report, 1} =>
    "  def contact_filter_report(contact_filter_report) do\n    ContactFilter.report(contact_filter_report)\n  end\n  def contact_filter_report(candidates, ground_network, opts \\\\ []) do\n    ContactFilter.report(candidates, ground_network, opts)\n  end",
  # {:contact_filter_report, 2}
  {:contact_filter_report, 2} =>
    "  def contact_filter_report(contact_filter_report) do\n    ContactFilter.report(contact_filter_report)\n  end\n  def contact_filter_report(candidates, ground_network, opts \\\\ []) do\n    ContactFilter.report(candidates, ground_network, opts)\n  end",
  # {:contact_filter_report, 3}
  {:contact_filter_report, 3} =>
    "  def contact_filter_report(contact_filter_report) do\n    ContactFilter.report(contact_filter_report)\n  end\n  def contact_filter_report(candidates, ground_network, opts \\\\ []) do\n    ContactFilter.report(candidates, ground_network, opts)\n  end",
  # {:contact_intent_summary, 1}
  {:contact_intent_summary, 1} =>
    "  def contact_intent_summary(contact_intents) do\n    ContactIntent.summary(contact_intents)\n  end\n  def contact_intent_summary(activities, opts) do\n    ContactIntent.summary(activities, opts)\n  end",
  # {:contact_intent_summary, 2}
  {:contact_intent_summary, 2} =>
    "  def contact_intent_summary(contact_intents) do\n    ContactIntent.summary(contact_intents)\n  end\n  def contact_intent_summary(activities, opts) do\n    ContactIntent.summary(activities, opts)\n  end",
  # {:eclipse_intervals, 1}
  {:eclipse_intervals, 1} =>
    "  def eclipse_intervals(trajectory, opts \\\\ []) do\n    Orbital.Events.Events.Products.eclipse(trajectory, opts)\n  end",
  # {:environment_models, 1}
  {:environment_models, 1} =>
    "  def environment_models(%{assumptions: _assumptions} = result_set),\n    do: Environment.records_for_result_set(result_set)\n  def environment_models(%{\"assumptions\" => assumptions}) when is_map(assumptions),\n    do: Environment.records_for_assumptions(assumptions)\n  def environment_models(%{} = assumptions), do: Environment.records_for_assumptions(assumptions)",
  # {:latitude_crossings, 2}
  {:latitude_crossings, 2} =>
    "  def latitude_crossings(trajectory, latitude_deg, opts \\\\ []) do\n    Orbital.Events.Events.Products.crossing(\n      trajectory,\n      opts |> Keyword.put(:crossing, :latitude) |> Keyword.put(:latitude_deg, latitude_deg)\n    )\n  end",
  # {:latitude_crossings, 3}
  {:latitude_crossings, 3} =>
    "  def latitude_crossings(trajectory, latitude_deg, opts \\\\ []) do\n    Orbital.Events.Events.Products.crossing(\n      trajectory,\n      opts |> Keyword.put(:crossing, :latitude) |> Keyword.put(:latitude_deg, latitude_deg)\n    )\n  end",
  # {:link_capacity_report, 1}
  {:link_capacity_report, 1} =>
    "  def link_capacity_report(link_capacity_report) do\n    LinkCapacity.report(link_capacity_report)\n  end\n  def link_capacity_report(contacts, selected_contacts, opts \\\\ []) do\n    LinkCapacity.report(contacts, selected_contacts, opts)\n  end",
  # {:link_capacity_report, 2}
  {:link_capacity_report, 2} =>
    "  def link_capacity_report(link_capacity_report) do\n    LinkCapacity.report(link_capacity_report)\n  end\n  def link_capacity_report(contacts, selected_contacts, opts \\\\ []) do\n    LinkCapacity.report(contacts, selected_contacts, opts)\n  end",
  # {:link_capacity_report, 3}
  {:link_capacity_report, 3} =>
    "  def link_capacity_report(link_capacity_report) do\n    LinkCapacity.report(link_capacity_report)\n  end\n  def link_capacity_report(contacts, selected_contacts, opts \\\\ []) do\n    LinkCapacity.report(contacts, selected_contacts, opts)\n  end",
  # {:link_capacity_summary, 1}
  {:link_capacity_summary, 1} =>
    "  def link_capacity_summary(link_capacity_report) do\n    LinkCapacity.summary(link_capacity_report)\n  end\n  def link_capacity_summary(contacts, selected_contacts, opts \\\\ []) do\n    LinkCapacity.summary(contacts, selected_contacts, opts)\n  end",
  # {:link_capacity_summary, 2}
  {:link_capacity_summary, 2} =>
    "  def link_capacity_summary(link_capacity_report) do\n    LinkCapacity.summary(link_capacity_report)\n  end\n  def link_capacity_summary(contacts, selected_contacts, opts \\\\ []) do\n    LinkCapacity.summary(contacts, selected_contacts, opts)\n  end",
  # {:link_capacity_summary, 3}
  {:link_capacity_summary, 3} =>
    "  def link_capacity_summary(link_capacity_report) do\n    LinkCapacity.summary(link_capacity_report)\n  end\n  def link_capacity_summary(contacts, selected_contacts, opts \\\\ []) do\n    LinkCapacity.summary(contacts, selected_contacts, opts)\n  end",
  # {:longitude_crossings, 2}
  {:longitude_crossings, 2} =>
    "  def longitude_crossings(trajectory, longitude_deg, opts \\\\ []) do\n    Orbital.Events.Events.Products.crossing(\n      trajectory,\n      opts |> Keyword.put(:crossing, :longitude) |> Keyword.put(:longitude_deg, longitude_deg)\n    )\n  end",
  # {:longitude_crossings, 3}
  {:longitude_crossings, 3} =>
    "  def longitude_crossings(trajectory, longitude_deg, opts \\\\ []) do\n    Orbital.Events.Events.Products.crossing(\n      trajectory,\n      opts |> Keyword.put(:crossing, :longitude) |> Keyword.put(:longitude_deg, longitude_deg)\n    )\n  end",
  # {:mission_plan_activity_apply_lifecycle_event, 2}
  {:mission_plan_activity_apply_lifecycle_event, 2} =>
    "  def mission_plan_activity_apply_lifecycle_event(activity, event) do\n    mission_plan_activity_apply_lifecycle_event!(activity, event)\n  end",
  # {:mission_plan_activity_apply_lifecycle_event!, 2}
  {:mission_plan_activity_apply_lifecycle_event!, 2} =>
    "  def mission_plan_activity_apply_lifecycle_event!(activity, event) do\n    activity\n    |> Activity.from_map!()\n    |> Activity.apply_lifecycle_event!(event)\n  end",
  # {:mission_plan_activity_approval_transition, 2}
  {:mission_plan_activity_approval_transition, 2} =>
    "  def mission_plan_activity_approval_transition(activity, approval_status) do\n    activity\n    |> Activity.from_map!()\n    |> Activity.approval_transition(approval_status)\n  end",
  # {:mission_plan_activity_approve, 1}
  {:mission_plan_activity_approve, 1} =>
    "  def mission_plan_activity_approve(activity) do\n    mission_plan_activity_approve!(activity)\n  end",
  # {:mission_plan_activity_approve!, 1}
  {:mission_plan_activity_approve!, 1} =>
    "  def mission_plan_activity_approve!(activity) do\n    activity\n    |> Activity.from_map!()\n    |> Activity.approve!()\n  end",
  # {:mission_plan_activity_cancel, 1}
  {:mission_plan_activity_cancel, 1} =>
    "  def mission_plan_activity_cancel(activity) do\n    mission_plan_activity_cancel!(activity)\n  end",
  # {:mission_plan_activity_cancel!, 1}
  {:mission_plan_activity_cancel!, 1} =>
    "  def mission_plan_activity_cancel!(activity) do\n    activity\n    |> Activity.from_map!()\n    |> Activity.cancel!()\n  end",
  # {:mission_plan_activity_delay, 1}
  {:mission_plan_activity_delay, 1} =>
    "  def mission_plan_activity_delay(activity) do\n    mission_plan_activity_delay!(activity)\n  end",
  # {:mission_plan_activity_delay!, 1}
  {:mission_plan_activity_delay!, 1} =>
    "  def mission_plan_activity_delay!(activity) do\n    activity\n    |> Activity.from_map!()\n    |> Activity.delay!()\n  end",
  # {:mission_plan_activity_from_map, 1}
  {:mission_plan_activity_from_map, 1} =>
    "  def mission_plan_activity_from_map(activity) do\n    mission_plan_activity_from_map!(activity)\n  end",
  # {:mission_plan_activity_lock, 1}
  {:mission_plan_activity_lock, 1} =>
    "  def mission_plan_activity_lock(activity) do\n    mission_plan_activity_lock!(activity)\n  end",
  # {:mission_plan_activity_lock!, 1}
  {:mission_plan_activity_lock!, 1} =>
    "  def mission_plan_activity_lock!(activity) do\n    activity\n    |> Activity.from_map!()\n    |> Activity.lock!()\n  end",
  # {:mission_plan_activity_precondition_summary, 1}
  {:mission_plan_activity_precondition_summary, 1} =>
    "  def mission_plan_activity_precondition_summary(activity) do\n    activity\n    |> Activity.from_map!()\n    |> Activity.precondition_summary()\n  end",
  # {:mission_plan_activity_put_approval_status, 2}
  {:mission_plan_activity_put_approval_status, 2} =>
    "  def mission_plan_activity_put_approval_status(activity, approval_status) do\n    mission_plan_activity_put_approval_status!(activity, approval_status)\n  end",
  # {:mission_plan_activity_put_approval_status!, 2}
  {:mission_plan_activity_put_approval_status!, 2} =>
    "  def mission_plan_activity_put_approval_status!(activity, approval_status) do\n    activity\n    |> Activity.from_map!()\n    |> Activity.put_approval_status!(approval_status)\n  end",
  # {:mission_plan_activity_put_status, 2}
  {:mission_plan_activity_put_status, 2} =>
    "  def mission_plan_activity_put_status(activity, status) do\n    mission_plan_activity_put_status!(activity, status)\n  end",
  # {:mission_plan_activity_put_status!, 2}
  {:mission_plan_activity_put_status!, 2} =>
    "  def mission_plan_activity_put_status!(activity, status) do\n    activity\n    |> Activity.from_map!()\n    |> Activity.put_status!(status)\n  end",
  # {:mission_plan_activity_record_completion, 1}
  {:mission_plan_activity_record_completion, 1} =>
    "  def mission_plan_activity_record_completion(activity) do\n    mission_plan_activity_record_completion!(activity)\n  end",
  # {:mission_plan_activity_record_completion!, 1}
  {:mission_plan_activity_record_completion!, 1} =>
    "  def mission_plan_activity_record_completion!(activity) do\n    activity\n    |> Activity.from_map!()\n    |> Activity.record_completion!()\n  end",
  # {:mission_plan_activity_record_execution, 1}
  {:mission_plan_activity_record_execution, 1} =>
    "  def mission_plan_activity_record_execution(activity) do\n    mission_plan_activity_record_execution!(activity)\n  end",
  # {:mission_plan_activity_record_execution!, 1}
  {:mission_plan_activity_record_execution!, 1} =>
    "  def mission_plan_activity_record_execution!(activity) do\n    activity\n    |> Activity.from_map!()\n    |> Activity.record_execution!()\n  end",
  # {:mission_plan_activity_record_failure, 1}
  {:mission_plan_activity_record_failure, 1} =>
    "  def mission_plan_activity_record_failure(activity) do\n    mission_plan_activity_record_failure!(activity)\n  end",
  # {:mission_plan_activity_record_failure!, 1}
  {:mission_plan_activity_record_failure!, 1} =>
    "  def mission_plan_activity_record_failure!(activity) do\n    activity\n    |> Activity.from_map!()\n    |> Activity.record_failure!()\n  end",
  # {:mission_plan_activity_record_miss, 1}
  {:mission_plan_activity_record_miss, 1} =>
    "  def mission_plan_activity_record_miss(activity) do\n    mission_plan_activity_record_miss!(activity)\n  end",
  # {:mission_plan_activity_record_miss!, 1}
  {:mission_plan_activity_record_miss!, 1} =>
    "  def mission_plan_activity_record_miss!(activity) do\n    activity\n    |> Activity.from_map!()\n    |> Activity.record_miss!()\n  end",
  # {:mission_plan_activity_record_partial, 1}
  {:mission_plan_activity_record_partial, 1} =>
    "  def mission_plan_activity_record_partial(activity) do\n    mission_plan_activity_record_partial!(activity)\n  end",
  # {:mission_plan_activity_record_partial!, 1}
  {:mission_plan_activity_record_partial!, 1} =>
    "  def mission_plan_activity_record_partial!(activity) do\n    activity\n    |> Activity.from_map!()\n    |> Activity.record_partial!()\n  end",
  # {:mission_plan_activity_reject, 1}
  {:mission_plan_activity_reject, 1} =>
    "  def mission_plan_activity_reject(activity) do\n    mission_plan_activity_reject!(activity)\n  end",
  # {:mission_plan_activity_reject!, 1}
  {:mission_plan_activity_reject!, 1} =>
    "  def mission_plan_activity_reject!(activity) do\n    activity\n    |> Activity.from_map!()\n    |> Activity.reject!()\n  end",
  # {:mission_plan_activity_start_execution, 1}
  {:mission_plan_activity_start_execution, 1} =>
    "  def mission_plan_activity_start_execution(activity) do\n    mission_plan_activity_start_execution!(activity)\n  end",
  # {:mission_plan_activity_start_execution!, 1}
  {:mission_plan_activity_start_execution!, 1} =>
    "  def mission_plan_activity_start_execution!(activity) do\n    activity\n    |> Activity.from_map!()\n    |> Activity.start_execution!()\n  end",
  # {:mission_plan_activity_status_transition, 2}
  {:mission_plan_activity_status_transition, 2} =>
    "  def mission_plan_activity_status_transition(activity, status) do\n    activity\n    |> Activity.from_map!()\n    |> Activity.status_transition(status)\n  end",
  # {:mission_plan_activity_transition_approval_status, 2}
  {:mission_plan_activity_transition_approval_status, 2} =>
    "  def mission_plan_activity_transition_approval_status(activity, approval_status) do\n    mission_plan_activity_transition_approval_status!(activity, approval_status)\n  end",
  # {:mission_plan_activity_transition_approval_status!, 2}
  {:mission_plan_activity_transition_approval_status!, 2} =>
    "  def mission_plan_activity_transition_approval_status!(activity, approval_status) do\n    activity\n    |> Activity.from_map!()\n    |> Activity.transition_approval_status!(approval_status)\n  end",
  # {:mission_plan_activity_transition_status, 2}
  {:mission_plan_activity_transition_status, 2} =>
    "  def mission_plan_activity_transition_status(activity, status) do\n    mission_plan_activity_transition_status!(activity, status)\n  end",
  # {:mission_plan_activity_transition_status!, 2}
  {:mission_plan_activity_transition_status!, 2} =>
    "  def mission_plan_activity_transition_status!(activity, status) do\n    activity\n    |> Activity.from_map!()\n    |> Activity.transition_status!(status)\n  end",
  # {:operator_review_package, 1}
  {:operator_review_package, 1} =>
    "  def operator_review_package(artifact), do: OperatorReview.from_artifact(artifact)\n  def operator_review_package(artifact, opts), do: OperatorReview.from_artifact(artifact, opts)",
  # {:operator_review_package, 2}
  {:operator_review_package, 2} =>
    "  def operator_review_package(artifact), do: OperatorReview.from_artifact(artifact)\n  def operator_review_package(artifact, opts), do: OperatorReview.from_artifact(artifact, opts)",
  # {:resource_filter_report, 1}
  {:resource_filter_report, 1} =>
    "  def resource_filter_report(resource_filter_report) do\n    ResourceFilter.report(resource_filter_report)\n  end\n  def resource_filter_report(candidates, summaries, opts \\\\ []) do\n    ResourceFilter.report(candidates, summaries, opts)\n  end",
  # {:resource_filter_report, 2}
  {:resource_filter_report, 2} =>
    "  def resource_filter_report(resource_filter_report) do\n    ResourceFilter.report(resource_filter_report)\n  end\n  def resource_filter_report(candidates, summaries, opts \\\\ []) do\n    ResourceFilter.report(candidates, summaries, opts)\n  end",
  # {:resource_filter_report, 3}
  {:resource_filter_report, 3} =>
    "  def resource_filter_report(resource_filter_report) do\n    ResourceFilter.report(resource_filter_report)\n  end\n  def resource_filter_report(candidates, summaries, opts \\\\ []) do\n    ResourceFilter.report(candidates, summaries, opts)\n  end",
  # {:resource_filter_summary, 1}
  {:resource_filter_summary, 1} =>
    "  def resource_filter_summary(resource_filter_report) do\n    ResourceFilter.summary(resource_filter_report)\n  end\n  def resource_filter_summary(resource_filter_report, opts)\n      when is_map(resource_filter_report) and is_list(opts) do\n    ResourceFilter.summary(resource_filter_report, opts)\n  end\n  def resource_filter_summary(candidates, summaries) do\n    ResourceFilter.summary(candidates, summaries, [])\n  end\n  def resource_filter_summary(candidates, summaries, opts) do\n    ResourceFilter.summary(candidates, summaries, opts)\n  end",
  # {:resource_filter_summary, 2}
  {:resource_filter_summary, 2} =>
    "  def resource_filter_summary(resource_filter_report) do\n    ResourceFilter.summary(resource_filter_report)\n  end\n  def resource_filter_summary(resource_filter_report, opts)\n      when is_map(resource_filter_report) and is_list(opts) do\n    ResourceFilter.summary(resource_filter_report, opts)\n  end\n  def resource_filter_summary(candidates, summaries) do\n    ResourceFilter.summary(candidates, summaries, [])\n  end\n  def resource_filter_summary(candidates, summaries, opts) do\n    ResourceFilter.summary(candidates, summaries, opts)\n  end",
  # {:resource_filter_summary, 3}
  {:resource_filter_summary, 3} =>
    "  def resource_filter_summary(resource_filter_report) do\n    ResourceFilter.summary(resource_filter_report)\n  end\n  def resource_filter_summary(resource_filter_report, opts)\n      when is_map(resource_filter_report) and is_list(opts) do\n    ResourceFilter.summary(resource_filter_report, opts)\n  end\n  def resource_filter_summary(candidates, summaries) do\n    ResourceFilter.summary(candidates, summaries, [])\n  end\n  def resource_filter_summary(candidates, summaries, opts) do\n    ResourceFilter.summary(candidates, summaries, opts)\n  end",
  # {:resource_projection_flow_report, 1}
  {:resource_projection_flow_report, 1} =>
    "  def resource_projection_flow_report(resource_projection_report) do\n    ResourceProjection.flow_report(resource_projection_report)\n  end\n  def resource_projection_flow_report(activities, summaries, opts \\\\ []) do\n    ResourceProjection.flow_report(activities, summaries, opts)\n  end",
  # {:resource_projection_flow_report, 2}
  {:resource_projection_flow_report, 2} =>
    "  def resource_projection_flow_report(resource_projection_report) do\n    ResourceProjection.flow_report(resource_projection_report)\n  end\n  def resource_projection_flow_report(activities, summaries, opts \\\\ []) do\n    ResourceProjection.flow_report(activities, summaries, opts)\n  end",
  # {:resource_projection_flow_report, 3}
  {:resource_projection_flow_report, 3} =>
    "  def resource_projection_flow_report(resource_projection_report) do\n    ResourceProjection.flow_report(resource_projection_report)\n  end\n  def resource_projection_flow_report(activities, summaries, opts \\\\ []) do\n    ResourceProjection.flow_report(activities, summaries, opts)\n  end",
  # {:resource_projection_report, 1}
  {:resource_projection_report, 1} =>
    "  def resource_projection_report(resource_projection_report) do\n    ResourceProjection.report(resource_projection_report)\n  end\n  def resource_projection_report(activities, summaries, opts \\\\ []) do\n    ResourceProjection.report(activities, summaries, opts)\n  end",
  # {:resource_projection_report, 2}
  {:resource_projection_report, 2} =>
    "  def resource_projection_report(resource_projection_report) do\n    ResourceProjection.report(resource_projection_report)\n  end\n  def resource_projection_report(activities, summaries, opts \\\\ []) do\n    ResourceProjection.report(activities, summaries, opts)\n  end",
  # {:resource_projection_report, 3}
  {:resource_projection_report, 3} =>
    "  def resource_projection_report(resource_projection_report) do\n    ResourceProjection.report(resource_projection_report)\n  end\n  def resource_projection_report(activities, summaries, opts \\\\ []) do\n    ResourceProjection.report(activities, summaries, opts)\n  end",
  # {:station_calendar_precedence_summary, 1}
  {:station_calendar_precedence_summary, 1} =>
    "  def station_calendar_precedence_summary(station_calendar_report) do\n    StationCalendar.precedence_summary(station_calendar_report)\n  end\n  def station_calendar_precedence_summary(contacts, station_calendar, opts) do\n    StationCalendar.precedence_summary(contacts, station_calendar, opts)\n  end",
  # {:station_calendar_precedence_summary, 3}
  {:station_calendar_precedence_summary, 3} =>
    "  def station_calendar_precedence_summary(station_calendar_report) do\n    StationCalendar.precedence_summary(station_calendar_report)\n  end\n  def station_calendar_precedence_summary(contacts, station_calendar, opts) do\n    StationCalendar.precedence_summary(contacts, station_calendar, opts)\n  end",
  # {:station_calendar_report, 1}
  {:station_calendar_report, 1} =>
    "  def station_calendar_report(station_calendar_report) do\n    StationCalendar.report(station_calendar_report)\n  end\n  def station_calendar_report(contacts, station_calendar, opts \\\\ []) do\n    StationCalendar.report(contacts, station_calendar, opts)\n  end",
  # {:station_calendar_report, 2}
  {:station_calendar_report, 2} =>
    "  def station_calendar_report(station_calendar_report) do\n    StationCalendar.report(station_calendar_report)\n  end\n  def station_calendar_report(contacts, station_calendar, opts \\\\ []) do\n    StationCalendar.report(contacts, station_calendar, opts)\n  end",
  # {:station_calendar_report, 3}
  {:station_calendar_report, 3} =>
    "  def station_calendar_report(station_calendar_report) do\n    StationCalendar.report(station_calendar_report)\n  end\n  def station_calendar_report(contacts, station_calendar, opts \\\\ []) do\n    StationCalendar.report(contacts, station_calendar, opts)\n  end",
  # {:station_reservation_hold_import_readiness_summary, 1}
  {:station_reservation_hold_import_readiness_summary, 1} =>
    "  def station_reservation_hold_import_readiness_summary(station_calendar_or_report, opts \\\\ []) do\n    StationCalendar.reservation_hold_import_readiness_summary(station_calendar_or_report, opts)\n  end\n  def station_reservation_hold_import_readiness_summary(contacts, station_calendar, opts) do\n    StationCalendar.reservation_hold_import_readiness_summary(contacts, station_calendar, opts)\n  end",
  # {:station_reservation_hold_import_readiness_summary, 2}
  {:station_reservation_hold_import_readiness_summary, 2} =>
    "  def station_reservation_hold_import_readiness_summary(station_calendar_or_report, opts \\\\ []) do\n    StationCalendar.reservation_hold_import_readiness_summary(station_calendar_or_report, opts)\n  end\n  def station_reservation_hold_import_readiness_summary(contacts, station_calendar, opts) do\n    StationCalendar.reservation_hold_import_readiness_summary(contacts, station_calendar, opts)\n  end",
  # {:station_reservation_hold_import_readiness_summary, 3}
  {:station_reservation_hold_import_readiness_summary, 3} =>
    "  def station_reservation_hold_import_readiness_summary(station_calendar_or_report, opts \\\\ []) do\n    StationCalendar.reservation_hold_import_readiness_summary(station_calendar_or_report, opts)\n  end\n  def station_reservation_hold_import_readiness_summary(contacts, station_calendar, opts) do\n    StationCalendar.reservation_hold_import_readiness_summary(contacts, station_calendar, opts)\n  end",
  # {:station_reservation_hold_summary, 1}
  {:station_reservation_hold_summary, 1} =>
    "  def station_reservation_hold_summary(station_calendar_or_report, opts \\\\ []) do\n    StationCalendar.reservation_hold_summary(station_calendar_or_report, opts)\n  end\n  def station_reservation_hold_summary(contacts, station_calendar, opts) do\n    StationCalendar.reservation_hold_summary(contacts, station_calendar, opts)\n  end",
  # {:station_reservation_hold_summary, 2}
  {:station_reservation_hold_summary, 2} =>
    "  def station_reservation_hold_summary(station_calendar_or_report, opts \\\\ []) do\n    StationCalendar.reservation_hold_summary(station_calendar_or_report, opts)\n  end\n  def station_reservation_hold_summary(contacts, station_calendar, opts) do\n    StationCalendar.reservation_hold_summary(contacts, station_calendar, opts)\n  end",
  # {:station_reservation_hold_summary, 3}
  {:station_reservation_hold_summary, 3} =>
    "  def station_reservation_hold_summary(station_calendar_or_report, opts \\\\ []) do\n    StationCalendar.reservation_hold_summary(station_calendar_or_report, opts)\n  end\n  def station_reservation_hold_summary(contacts, station_calendar, opts) do\n    StationCalendar.reservation_hold_summary(contacts, station_calendar, opts)\n  end",
  # {:station_reservation_report, 1}
  {:station_reservation_report, 1} =>
    "  def station_reservation_report(station_calendar_report, opts \\\\ []) do\n    StationCalendar.reservation_report(station_calendar_report, opts)\n  end\n  def station_reservation_report(contacts, station_calendar, opts) do\n    StationCalendar.reservation_report(contacts, station_calendar, opts)\n  end",
  # {:station_reservation_report, 2}
  {:station_reservation_report, 2} =>
    "  def station_reservation_report(station_calendar_report, opts \\\\ []) do\n    StationCalendar.reservation_report(station_calendar_report, opts)\n  end\n  def station_reservation_report(contacts, station_calendar, opts) do\n    StationCalendar.reservation_report(contacts, station_calendar, opts)\n  end",
  # {:station_reservation_report, 3}
  {:station_reservation_report, 3} =>
    "  def station_reservation_report(station_calendar_report, opts \\\\ []) do\n    StationCalendar.reservation_report(station_calendar_report, opts)\n  end\n  def station_reservation_report(contacts, station_calendar, opts) do\n    StationCalendar.reservation_report(contacts, station_calendar, opts)\n  end",
  # {:station_reservation_review_summary, 1}
  {:station_reservation_review_summary, 1} =>
    "  def station_reservation_review_summary(station_calendar_or_report, opts \\\\ []) do\n    StationCalendar.reservation_review_summary(station_calendar_or_report, opts)\n  end\n  def station_reservation_review_summary(contacts, station_calendar, opts) do\n    StationCalendar.reservation_review_summary(contacts, station_calendar, opts)\n  end",
  # {:station_reservation_review_summary, 2}
  {:station_reservation_review_summary, 2} =>
    "  def station_reservation_review_summary(station_calendar_or_report, opts \\\\ []) do\n    StationCalendar.reservation_review_summary(station_calendar_or_report, opts)\n  end\n  def station_reservation_review_summary(contacts, station_calendar, opts) do\n    StationCalendar.reservation_review_summary(contacts, station_calendar, opts)\n  end",
  # {:station_reservation_review_summary, 3}
  {:station_reservation_review_summary, 3} =>
    "  def station_reservation_review_summary(station_calendar_or_report, opts \\\\ []) do\n    StationCalendar.reservation_review_summary(station_calendar_or_report, opts)\n  end\n  def station_reservation_review_summary(contacts, station_calendar, opts) do\n    StationCalendar.reservation_review_summary(contacts, station_calendar, opts)\n  end",
  # {:target_visibility_windows, 2}
  {:target_visibility_windows, 2} =>
    "  def target_visibility_windows(trajectory, target, opts \\\\ []) do\n    Orbital.Events.Events.Products.visibility(\n      trajectory,\n      Keyword.put(opts, :target, target)\n    )\n  end",
  # {:target_visibility_windows, 3}
  {:target_visibility_windows, 3} =>
    "  def target_visibility_windows(trajectory, target, opts \\\\ []) do\n    Orbital.Events.Events.Products.visibility(\n      trajectory,\n      Keyword.put(opts, :target, target)\n    )\n  end",
  # {:timeline_diff_report, 1}
  {:timeline_diff_report, 1} =>
    "  def timeline_diff_report(timeline_diff_report) do\n    Timeline.diff_report(timeline_diff_report)\n  end\n  def timeline_diff_report(source_activities, replacement_activities, opts \\\\ []) do\n    Timeline.diff_report(source_activities, replacement_activities, opts)\n  end",
  # {:timeline_diff_report, 2}
  {:timeline_diff_report, 2} =>
    "  def timeline_diff_report(timeline_diff_report) do\n    Timeline.diff_report(timeline_diff_report)\n  end\n  def timeline_diff_report(source_activities, replacement_activities, opts \\\\ []) do\n    Timeline.diff_report(source_activities, replacement_activities, opts)\n  end",
  # {:timeline_diff_report, 3}
  {:timeline_diff_report, 3} =>
    "  def timeline_diff_report(timeline_diff_report) do\n    Timeline.diff_report(timeline_diff_report)\n  end\n  def timeline_diff_report(source_activities, replacement_activities, opts \\\\ []) do\n    Timeline.diff_report(source_activities, replacement_activities, opts)\n  end",
  # {:timeline_diff_summary, 1}
  {:timeline_diff_summary, 1} =>
    "  def timeline_diff_summary(timeline_diff_report) do\n    Timeline.diff_summary(timeline_diff_report)\n  end\n  def timeline_diff_summary(source_activities, replacement_activities, opts \\\\ []) do\n    Timeline.diff_summary(source_activities, replacement_activities, opts)\n  end",
  # {:timeline_diff_summary, 2}
  {:timeline_diff_summary, 2} =>
    "  def timeline_diff_summary(timeline_diff_report) do\n    Timeline.diff_summary(timeline_diff_report)\n  end\n  def timeline_diff_summary(source_activities, replacement_activities, opts \\\\ []) do\n    Timeline.diff_summary(source_activities, replacement_activities, opts)\n  end",
  # {:timeline_diff_summary, 3}
  {:timeline_diff_summary, 3} =>
    "  def timeline_diff_summary(timeline_diff_report) do\n    Timeline.diff_summary(timeline_diff_report)\n  end\n  def timeline_diff_summary(source_activities, replacement_activities, opts \\\\ []) do\n    Timeline.diff_summary(source_activities, replacement_activities, opts)\n  end",
  # {:timeline_transition_application_report, 1}
  {:timeline_transition_application_report, 1} =>
    "  def timeline_transition_application_report(transition_application_report) do\n    Timeline.transition_application_report(transition_application_report)\n  end\n  def timeline_transition_application_report(\n        source_activities,\n        replacement_activities,\n        opts \\\\ []\n      ) do\n    Timeline.transition_application_report(source_activities, replacement_activities, opts)\n  end",
  # {:timeline_transition_application_report, 2}
  {:timeline_transition_application_report, 2} =>
    "  def timeline_transition_application_report(transition_application_report) do\n    Timeline.transition_application_report(transition_application_report)\n  end\n  def timeline_transition_application_report(\n        source_activities,\n        replacement_activities,\n        opts \\\\ []\n      ) do\n    Timeline.transition_application_report(source_activities, replacement_activities, opts)\n  end",
  # {:timeline_transition_application_report, 3}
  {:timeline_transition_application_report, 3} =>
    "  def timeline_transition_application_report(transition_application_report) do\n    Timeline.transition_application_report(transition_application_report)\n  end\n  def timeline_transition_application_report(\n        source_activities,\n        replacement_activities,\n        opts \\\\ []\n      ) do\n    Timeline.transition_application_report(source_activities, replacement_activities, opts)\n  end",
  # {:timeline_transition_application_summary, 1}
  {:timeline_transition_application_summary, 1} =>
    "  def timeline_transition_application_summary(transition_application_report) do\n    Timeline.transition_application_summary(transition_application_report)\n  end\n  def timeline_transition_application_summary(\n        source_activities,\n        replacement_activities,\n        opts \\\\ []\n      ) do\n    Timeline.transition_application_summary(source_activities, replacement_activities, opts)\n  end",
  # {:timeline_transition_application_summary, 2}
  {:timeline_transition_application_summary, 2} =>
    "  def timeline_transition_application_summary(transition_application_report) do\n    Timeline.transition_application_summary(transition_application_report)\n  end\n  def timeline_transition_application_summary(\n        source_activities,\n        replacement_activities,\n        opts \\\\ []\n      ) do\n    Timeline.transition_application_summary(source_activities, replacement_activities, opts)\n  end",
  # {:timeline_transition_application_summary, 3}
  {:timeline_transition_application_summary, 3} =>
    "  def timeline_transition_application_summary(transition_application_report) do\n    Timeline.transition_application_summary(transition_application_report)\n  end\n  def timeline_transition_application_summary(\n        source_activities,\n        replacement_activities,\n        opts \\\\ []\n      ) do\n    Timeline.transition_application_summary(source_activities, replacement_activities, opts)\n  end",
  # {:timeline_transition_selected_activities, 1}
  {:timeline_transition_selected_activities, 1} =>
    "  def timeline_transition_selected_activities(transition_application_report) do\n    Timeline.transition_selected_activities(transition_application_report)\n  end\n  def timeline_transition_selected_activities(\n        source_activities,\n        replacement_activities,\n        opts \\\\ []\n      ) do\n    Timeline.transition_selected_activities(source_activities, replacement_activities, opts)\n  end",
  # {:timeline_transition_selected_activities, 2}
  {:timeline_transition_selected_activities, 2} =>
    "  def timeline_transition_selected_activities(transition_application_report) do\n    Timeline.transition_selected_activities(transition_application_report)\n  end\n  def timeline_transition_selected_activities(\n        source_activities,\n        replacement_activities,\n        opts \\\\ []\n      ) do\n    Timeline.transition_selected_activities(source_activities, replacement_activities, opts)\n  end",
  # {:timeline_transition_selected_activities, 3}
  {:timeline_transition_selected_activities, 3} =>
    "  def timeline_transition_selected_activities(transition_application_report) do\n    Timeline.transition_selected_activities(transition_application_report)\n  end\n  def timeline_transition_selected_activities(\n        source_activities,\n        replacement_activities,\n        opts \\\\ []\n      ) do\n    Timeline.transition_selected_activities(source_activities, replacement_activities, opts)\n  end"
}
