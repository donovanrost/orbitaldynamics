defmodule OrbitalDynamics.CampaignEvidence.Families.LinkCapacity.Branches do
  @moduledoc """
  The branches stage of the link capacity family: a derived branch for every row of a link
  capacity report that shows a downlink shortfall, and for every relay data path row whose
  custody, latency or risk status needs attention.

  The branch shape and its disambiguation are declared (`Orbital.Lineage.Branch`); the event
  fields are declared as row specs (`Orbital.Lineage.Rows`); what counts as pressure and how the
  contacts, windows and sources of a row are found stays here.
  """

  alias Orbital.Artifact.Encoding
  alias Orbital.Lineage.{Branch, Rows}
  alias OrbitalDynamics.CampaignEvidence.Families.ContactAllocation

  alias OrbitalDynamics.CampaignPlanner.{
    ActivityTiming,
    DownlinkActivityNormalization,
    ScalarValues,
    ValueEncoding
  }

  @normal_custody ["confirmed", "acknowledged", "delivered", "nominal"]
  @normal_latency ["within_limit", "nominal", "on_time"]
  @normal_risk ["nominal", "low"]

  @summary_prefix "_relay_data_path_summary_"
  @summary_fields ~w(
    assumptions route_count relay_route_count direct_downlink_route_count custody_status_counts
    latency_status_counts risk_status_counts route_ids_by_custody_status
    route_ids_by_latency_status route_ids_by_risk_status route_ids_by_ground_station_id
  )

  @doc "The branch declaration (see `Orbital.Lineage.Branch`)."
  def branch_declaration do
    %{
      fragment: &ValueEncoding.branch_id_fragment/1,
      id: {"derived_link_capacity_pressure_", [{:fun, &station_id/1}]},
      label: {"Derived link capacity pressure ", {:fun, &station_id/1}},
      metadata: [
        {"link_capacity_source_report", "source_report"},
        {"downlink_requirement_status", "downlink_requirement_status"},
        {"actual_downlink_completion_ratio", "actual_downlink_completion_ratio"},
        {"actual_downlink_requirement_status", "actual_downlink_requirement_status"}
      ],
      disambiguation: %{
        base_key: "link_capacity_branch_base_id",
        identity_key: "link_capacity_branch_identity",
        identity:
          {:first_stable,
           ~w(source_window_id source_window_ids source_activity_ids route_id ground_downlink_contact_id downlink_completion_source downlink_completion_sources required_downlink_mb),
           &ScalarValues.stable_id_string?/1}
      }
    }
  end

  # The branch id and label name the station, or "all_stations".
  defp station_id(row), do: ground_station_id(row) || "all_stations"

  ## From reports

  @doc "The branches of the collected reports (`[{path, report}]`)."
  def from_reports(entries) do
    Enum.flat_map(entries, fn {path, report} ->
      trust_boundary =
        Map.get(report, "trust_boundary") || get_in(report, ["provenance", "trust_boundary"])

      report
      |> rows()
      |> Enum.map(&Map.put(&1, "_source_report_trust_boundary", trust_boundary))
      |> Enum.flat_map(&build(&1, path))
    end)
  end

  @doc "The rows of a report that are checked for pressure."
  def rows(%{"rows" => rows} = report) when is_list(rows) do
    if relay_data_path_summary?(report) do
      relay_pressure_rows(report)
    else
      rows =
        rows
        |> Enum.map(&Encoding.encode_value/1)
        |> Enum.map(&Map.put_new(&1, "source_report", "rows"))

      if Enum.any?(rows, &pressure_row?/1) do
        rows
      else
        [Map.put(report, "source_report", "top_level")]
      end
    end
  end

  def rows(%{} = report) do
    if relay_data_path_summary?(report),
      do: relay_pressure_rows(report),
      else: [Map.put(report, "source_report", "top_level")]
  end

  @doc "The branches (none or one) of a row found at `source_path`."
  def build(row, source_path),
    do: Branch.build(branch_declaration(), row, pressure_event(row, source_path), source_path)

  @doc "Gives branches that share an id distinct ids."
  def disambiguate(branches), do: Branch.disambiguate(branches, branch_declaration())

  ## Pressure

  @doc "Whether the row has a positive downlink shortfall."
  def pressure_row?(row), do: row |> shortfall_mb() |> ScalarValues.positive_number?()

  @doc "Whether the row has a positive selected downlink shortfall."
  def selected_shortfall_pressure?(row) do
    row
    |> Map.get("selected_downlink_shortfall_mb")
    |> ScalarValues.numeric_or_nil()
    |> ScalarValues.positive_number?()
  end

  defp shortfall_mb(row) do
    [row["selected_downlink_shortfall_mb"], row["actual_downlink_shortfall_mb"]]
    |> Enum.map(&ScalarValues.numeric_or_nil/1)
    |> Enum.find(&ScalarValues.positive_number?/1)
  end

  defp relay_pressure?(row) do
    row["custody_status"] not in [nil, "" | @normal_custody] or
      row["latency_status"] not in [nil, "" | @normal_latency] or
      row["risk_status"] not in [nil, "" | @normal_risk]
  end

  defp relay_data_path_summary?(%{} = report) do
    Map.get(report, "schema_contract") == "relay_data_path_summary.v1" or
      Map.get(report, "source_summary_schema_contract") == "relay_data_path_summary.v1" or
      Map.get(report, "model") == "artifact_only_relay_data_path_summary" or
      Map.get(report, "source_summary_model") == "artifact_only_relay_data_path_summary"
  end

  defp relay_pressure_rows(report) do
    report = Encoding.encode_value(report)

    rows =
      report
      |> Map.get("rows", [])
      |> List.wrap()
      |> Enum.map(&Encoding.encode_value/1)
      |> Enum.filter(&relay_pressure?/1)
      |> Enum.map(&relay_pressure_row(&1, report))

    if rows == [] and relay_pressure?(report),
      do: [relay_pressure_row(report, report)],
      else: rows
  end

  # The row, marked as a relay data path row and carrying the summary values its event reports.
  defp relay_pressure_row(row, report) do
    Enum.reduce(@summary_fields, row, fn field, row ->
      Map.put(row, @summary_prefix <> field, Map.get(report, field))
    end)
    |> Map.put_new("source_report", "relay_data_path_summary.rows")
    |> Map.put("_relay_data_path_summary", true)
  end

  ## Events

  defp pressure_event(%{"_relay_data_path_summary" => true} = row, source_path),
    do: Rows.build(relay_event_spec(), row, %{source_path: source_path})

  defp pressure_event(row, source_path) do
    shortfall = shortfall_mb(row)

    if is_number(shortfall) and shortfall > 0.0 do
      Rows.build(shortfall_event_spec(), row, %{source_path: source_path, shortfall: shortfall})
    end
  end

  defp shortfall_event_spec do
    %{
      computed: [
        {"type", {:const, "downlink_completion_gap"}},
        {"ground_station_id", {:fun, &ground_station_id/1}},
        {"required_contacts", {:const, 1}},
        {"planned_contacts", {:fun, &planned_contacts/1}},
        {"required_downlink_mb", {:env, :shortfall}},
        {"planned_downlink_mb", {:const, 0.0}},
        {"starts_at_s", {:fun, &(ActivityTiming.activity_raw_start(&1) || 0.0)}},
        {"ends_at_s", {:fun, &ActivityTiming.activity_raw_end/1}},
        {"source_activity_ids", {:fun, &source_contact_ids/1}},
        {"source_window_id", {:fun, &source_window_id/1}},
        {"source_window_ids", {:fun, &source_window_ids/1}},
        {"derivation_reasons", {:fun, &pressure_reasons/1}},
        {"feedback_source", {:env, :source_path}},
        {"feedback_scope", {:const, "link_capacity"}},
        {"trust_boundary", {:fun, &trust_boundary/1}},
        {"downlink_demand_sources", {:fun, &downlink_demand_sources/1}},
        {"downlink_completion_sources", {:fun, &downlink_completion_sources/1}}
      ],
      passthrough: ~w(
        selected_capacity_adjusted_throughput_mb selected_downlink_shortfall_mb
        actual_throughput_mb actual_downlink_completion_ratio actual_downlink_shortfall_mb
        downlink_requirement_status actual_downlink_requirement_status
        downlink_completion_source
      ),
      compact: &ValueEncoding.compact_map/1
    }
  end

  defp relay_event_spec do
    values = fn fields -> {:fun, &relay_values(&1, fields)} end
    number = fn key -> {:map, &ScalarValues.numeric_or_nil/1, key} end

    %{
      computed: [
        {"type", {:const, "relay_data_path_pressure"}},
        {"ground_station_id", {:fun, &ground_station_id/1}},
        {"route_ids", values.(["route_id", "route_ids"])},
        {"source_spacecraft_ids", values.(["source_spacecraft_id", "source_spacecraft_ids"])},
        {"relay_spacecraft_ids",
         values.(["relay_spacecraft_id", "relay_spacecraft_ids", "relay_chain_spacecraft_ids"])},
        {"relay_chain_spacecraft_ids", values.(["relay_chain_spacecraft_ids"])},
        {"relay_hop_count", number.("relay_hop_count")},
        {"ground_downlink_contact_ids",
         values.(["ground_downlink_contact_id", "ground_downlink_contact_ids"])},
        {"latency_s", number.("latency_s")},
        {"latency_limit_s", number.("latency_limit_s")},
        {"risk_reasons", values.(["risk_reason", "risk_reasons"])},
        {"product_ids", values.(["product_id", "product_ids"])},
        {"collection_ids", values.(["collection_id", "collection_ids"])},
        {"route_count", number.(@summary_prefix <> "route_count")},
        {"relay_route_count", number.(@summary_prefix <> "relay_route_count")},
        {"direct_downlink_route_count",
         number.(@summary_prefix <> "direct_downlink_route_count")},
        {"custody_status_counts", @summary_prefix <> "custody_status_counts"},
        {"latency_status_counts", @summary_prefix <> "latency_status_counts"},
        {"risk_status_counts", @summary_prefix <> "risk_status_counts"},
        {"route_ids_by_custody_status", @summary_prefix <> "route_ids_by_custody_status"},
        {"route_ids_by_latency_status", @summary_prefix <> "route_ids_by_latency_status"},
        {"route_ids_by_risk_status", @summary_prefix <> "route_ids_by_risk_status"},
        {"route_ids_by_ground_station_id", @summary_prefix <> "route_ids_by_ground_station_id"},
        {"derivation_reasons", {:fun, &relay_reasons/1}},
        {"feedback_source", {:env, :source_path}},
        {"feedback_scope", {:const, "link_capacity"}},
        {"feedback_key", {:first, ["route_id", "ground_downlink_contact_id"]}},
        {"trust_boundary", {:fun, &trust_boundary/1}},
        {"assumptions", @summary_prefix <> "assumptions"}
      ],
      passthrough:
        ~w(route_id source_spacecraft_id ground_downlink_contact_id custody_status latency_status risk_status),
      compact: &ValueEncoding.compact_map/1
    }
  end

  defp relay_reasons(row) do
    [
      {row["custody_status"] not in [nil, "" | @normal_custody],
       "relay_data_path_custody_#{row["custody_status"]}"},
      {row["latency_status"] not in [nil, "" | @normal_latency],
       "relay_data_path_latency_#{row["latency_status"]}"},
      {row["risk_status"] not in [nil, "" | @normal_risk],
       "relay_data_path_risk_#{row["risk_status"]}"}
    ]
    |> Enum.filter(&elem(&1, 0))
    |> Enum.map(&elem(&1, 1))
    |> Enum.reject(&(&1 in [nil, ""]))
    |> Kernel.++(relay_values(row, ["risk_reason", "risk_reasons"]) || [])
    |> Enum.uniq()
  end

  defp pressure_reasons(row) do
    [
      {"selected_downlink_shortfall_mb", "link_capacity_selected_downlink_shortfall"},
      {"actual_downlink_shortfall_mb", "link_capacity_actual_downlink_shortfall"}
    ]
    |> Enum.filter(fn {field, _reason} ->
      row[field] |> ScalarValues.numeric_or_nil() |> ScalarValues.positive_number?()
    end)
    |> Enum.map(&elem(&1, 1))
  end

  # Sorted distinct encoded values of the row's fields, `nil` without any.
  defp relay_values(row, fields) do
    fields
    |> Enum.flat_map(&List.wrap(Map.get(row, &1)))
    |> sorted_values()
  end

  defp sorted_values(values) do
    values
    |> Enum.map(&Encoding.encode_value/1)
    |> Enum.reject(&(&1 in [nil, ""]))
    |> Enum.uniq()
    |> Enum.sort()
    |> case do
      [] -> nil
      values -> values
    end
  end

  ## Row facts

  defp ground_station_id(row) do
    Enum.find(
      [
        row["ground_station_id"],
        row["station_id"],
        DownlinkActivityNormalization.nested_ground_station_id(row)
      ],
      &ScalarValues.stable_id_string?/1
    )
  end

  @contact_fields ~w(
    selected_contact_ids selected_contact_id actual_throughput_contact_ids
    actual_throughput_contact_id actual_completion_contact_ids actual_completion_contact_id
    required_downlink_contact_ids required_downlink_contact_id contact_ids contact_id
    selected_contacts selected_contact actual_throughput_contacts actual_throughput_contact
    actual_completion_contacts actual_completion_contact required_downlink_contacts
    required_downlink_contact source_contacts source_contact contacts contact
  )

  defp source_contact_values(row), do: @contact_fields |> Enum.map(&row[&1]) |> List.flatten()

  defp contact_id(%{} = contact),
    do: contact |> Encoding.encode_value() |> ContactAllocation.Branches.contact_identity()

  defp contact_id(value), do: value

  defp source_contact_ids(row) do
    row
    |> source_contact_values()
    |> Enum.map(&contact_id/1)
    |> Enum.filter(&ScalarValues.stable_id_string?/1)
    |> Enum.uniq()
    |> Enum.sort()
    |> case do
      [] -> nil
      ids -> ids
    end
  end

  defp planned_contacts(row) do
    case ScalarValues.numeric_or_nil(row["selected_contact_count"]) do
      value when is_number(value) ->
        value

      _value ->
        [
          row["selected_contact_ids"],
          row["selected_contact_id"],
          row["selected_contacts"],
          row["selected_contact"]
        ]
        |> List.flatten()
        |> Enum.map(&contact_id/1)
        |> Enum.filter(&ScalarValues.stable_id_string?/1)
        |> Enum.uniq()
        |> length()
    end
  end

  defp source_window_id(row) do
    case source_window_ids(row) do
      [source_window_id] -> source_window_id
      _source_window_ids -> nil
    end
  end

  defp source_window_ids(row) do
    contact_window_ids =
      row
      |> source_contact_values()
      |> Enum.filter(&is_map/1)
      |> Enum.map(&Encoding.encode_value/1)
      |> Enum.flat_map(fn contact ->
        [
          activity_source_window_id(contact),
          get_in(contact, ["activity_context", "source_window_id"])
        ]
      end)

    [
      row["source_window_id"],
      row["source_window_ids"],
      get_in(row, ["source_window", "id"]),
      get_in(row, ["activity_context", "source_window_id"]),
      contact_window_ids
    ]
    |> List.flatten()
    |> Enum.map(&Encoding.encode_value/1)
    |> Enum.filter(&ScalarValues.stable_id_string?/1)
    |> Enum.uniq()
    |> Enum.sort()
    |> case do
      [] -> nil
      ids -> ids
    end
  end

  defp activity_source_window_id(activity) do
    activity["source_window_id"] || get_in(activity, ["source_window", "id"]) ||
      get_in(activity, ["metadata", "source_window_id"])
  end

  defp downlink_demand_sources(row) do
    case downlink_sources(row, ["downlink_demand_source", "downlink_demand_sources"]) do
      [] -> downlink_completion_sources(row)
      sources -> sources
    end
  end

  defp downlink_completion_sources(row) do
    case downlink_sources(row, ["downlink_completion_source", "downlink_completion_sources"]) do
      [] -> nil
      sources -> sources
    end
  end

  # The row's own values, then those of its source contacts (also under their throughput model
  # and activity context).
  defp downlink_sources(row, fields) do
    contact_values =
      row
      |> source_contact_values()
      |> Enum.filter(&is_map/1)
      |> Enum.map(&Encoding.encode_value/1)
      |> Enum.flat_map(fn contact ->
        Enum.flat_map(fields, fn field ->
          [
            contact[field],
            get_in(contact, ["throughput_model", field]),
            get_in(contact, ["activity_context", field])
          ]
        end)
      end)

    [Enum.map(fields, &row[&1]), contact_values]
    |> List.flatten()
    |> Enum.map(&Encoding.encode_value/1)
    |> Enum.reject(&(&1 in [nil, ""]))
    |> Enum.uniq()
    |> Enum.sort()
  end

  defp trust_boundary(row) do
    Map.get(row, "trust_boundary") ||
      get_in(row, ["provenance", "trust_boundary"]) ||
      get_in(row, ["source_link_capacity", "trust_boundary"]) ||
      get_in(row, ["source_link_capacity", "provenance", "trust_boundary"]) ||
      row["_source_report_trust_boundary"]
  end
end
