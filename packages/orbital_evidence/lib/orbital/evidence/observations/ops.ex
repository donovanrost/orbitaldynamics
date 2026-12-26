defmodule Orbital.Evidence.Observations.Ops do
  @moduledoc """
  The operation vocabulary of `Orbital.Evidence.Observations`.

  Observation declarations (`priv/observations/*.json`) are data; each `{"name": [args]}`
  expression calls one operation here with already-evaluated arguments. `call/2` dispatches by
  name: first the small set of general operations (`"get"`, `"or"`, `"join"`, row filters,
  counting, ...), then the registered row/summary helpers (grouping, counting and
  summarising rows) carried over from the per-contract extractors.

  Row predicates are data too: a map such as `%{"eq" => ["status", "passed"]}` evaluated by
  `test/2`.
  """

  @rules_path Path.expand("../../../../priv/observations/_pressure_rules.json", __DIR__)
  @external_resource @rules_path
  @pressure_rules @rules_path |> File.read!() |> JSON.decode!()

  @helpers [
             branch_ids_by_selected_status: 1,
             candidate_filter_candidate_id_keys: 1,
             candidate_filter_provenance_keys: 2,
             candidate_filter_provenance_rows: 2,
             candidate_refresh_source_report_inputs: 1,
             candidate_refresh_source_report_row_count: 1,
             capacity_pack_rows: 1,
             contact_allocation_review_row?: 1,
             contact_allocation_status_blocked_row?: 1,
             contact_filter_branch_local_contact_filter_pressure?: 1,
             contact_filter_branch_local_station_suppression_pressure?: 1,
             contact_ids_by_direction_and_ground_station_id: 1,
             count: 2,
             count_collection: 2,
             count_grouped_values: 1,
             count_map_values: 1,
             count_rows_by_value: 2,
             count_rows_matching: 3,
             count_rows_with_key: 2,
             count_rows_with_list_value: 3,
             counteroffer_timing_shift_count: 1,
             first_map_value: 2,
             group_row_ids_by_nested_value: 3,
             group_row_ids_by_present_value: 3,
             group_row_ids_by_value: 3,
             group_row_list_ids_by_list_value: 3,
             group_row_list_ids_by_value: 3,
             identity_matches_plan_id?: 2,
             integrity_row_ids_by_issue_type: 2,
             joined_row_values: 3,
             joined_subsystem_state_keys: 1,
             lifecycle_summary_review_activity_keys: 1,
             lifecycle_summary_timeline_ids_by_list_value: 2,
             lifecycle_summary_timeline_keys: 2,
             link_capacity_branch_local_actual_throughput_pressure?: 1,
             link_capacity_branch_local_capacity_adjusted_throughput_pressure?: 1,
             link_capacity_branch_local_link_capacity_pressure?: 1,
             link_capacity_station_count: 1,
             list_value_counts: 1,
             list_values: 2,
             map_field: 2,
             map_rows: 2,
             map_value: 2,
             max_numeric: 2,
             merge_row_count_maps: 2,
             min_numeric: 2,
             nested_row_value_counts: 2,
             normalize_optional_string: 1,
             numeric_delta: 2,
             numeric_value_count: 2,
             objective_gap_branch_local_gap_pressure?: 2,
             objective_gap_branch_local_objective_gap_pressure?: 3,
             objective_gap_branch_local_routing_pressure?: 1,
             operational_timeline_row_ids_by_integrity_status: 1,
             optional_row_id_keys: 2,
             optional_stable_id_keys: 1,
             pareto_ids_by_frontier_status: 1,
             positive_integer_observation?: 2,
             provider_counteroffer_end_delta_s: 1,
             provider_counteroffer_start_delta_s: 1,
             provider_reservation_no_request_rows: 3,
             refresh_budget_branch_local_budget_pressure?: 1,
             refresh_budget_branch_local_candidate_limit_applied?: 1,
             reject_empty_grouped_values: 1,
             reservation_hold_status_count: 1,
             resource_projection_battery_handoff_count: 1,
             resource_projection_pressure_row?: 1,
             row_value_counts: 2,
             safety_case_evidence_by_contract: 2,
             schema_validation_batch_report_status_count: 2,
             semantic_change_reasons: 2,
             sort_grouped_values: 1,
             source_review_battery_handoff_count: 1,
             stable_id_keys: 1,
             stable_row_id_keys: 2,
             stable_row_list_id_keys: 2,
             stale_reservation_hold_count: 1,
             station_calendar_branch_local_station_availability_pressure?: 1,
             station_calendar_branch_local_station_calendar_pressure?: 1,
             station_pressure_rows: 1,
             station_reservation_ids: 1,
             station_reservation_ids_by_match_status: 1,
             station_reservation_status_counts: 1,
             sum_list_counts: 2,
             sum_numeric: 2,
             sum_rows_numeric: 2,
             unique_list_value_count: 2,
             unique_row_values: 2,
             unique_value_count: 2,
             valid_id?: 2,
             vector_magnitude: 1
           ]
           |> Map.new(fn {name, arity} -> {Atom.to_string(name), {name, arity}} end)

  @doc "Evaluates operation `name` on evaluated `args`."
  @spec call(String.t(), [term()]) :: term()
  def call(name, args) when is_binary(name) and is_list(args) do
    case builtin(name, args) do
      {:ok, value} -> value
      :error -> helper(name, args)
    end
  end

  defp helper(name, args) do
    case Map.fetch(@helpers, name) do
      {:ok, {fun, arity}} when length(args) == arity ->
        apply(__MODULE__, fun, args)

      _other ->
        raise ArgumentError, "unsupported observation operation: #{inspect(name)}/#{length(args)}"
    end
  end

  # -- general operations ------------------------------------------------------------------

  defp builtin("get", [map, key]), do: {:ok, get(map, key)}

  defp builtin("get_default", [map, key, default]) when is_map(map),
    do: {:ok, Map.get(map, key, default)}

  defp builtin("get_default", [_map, _key, default]), do: {:ok, default}
  defp builtin("or", [a, b]), do: {:ok, a || b}
  defp builtin("bor", [a, b]), do: {:ok, a || b}
  defp builtin("band", [a, b]), do: {:ok, a && b}
  defp builtin("not", [a]), do: {:ok, not a}
  defp builtin("member", [value, list]) when is_list(list), do: {:ok, value in list}
  defp builtin("length", [list]) when is_list(list), do: {:ok, length(list)}
  defp builtin("length", [_other]), do: {:ok, 0}

  defp builtin("if", [condition, then_value, else_value]),
    do: {:ok, if(condition, do: then_value, else: else_value)}

  defp builtin("gt", [a, b]), do: {:ok, a > b}
  defp builtin("gte", [a, b]), do: {:ok, a >= b}
  defp builtin("lt", [a, b]), do: {:ok, a < b}
  defp builtin("eq", [a, b]), do: {:ok, a == b}
  defp builtin("neq", [a, b]), do: {:ok, a != b}
  defp builtin("add", [a, b]), do: {:ok, a + b}
  defp builtin("sub", [a, b]), do: {:ok, a - b}
  defp builtin("map_size", [map]) when is_map(map), do: {:ok, map_size(map)}
  defp builtin("join", [list, separator]), do: {:ok, Enum.join(list, separator)}
  defp builtin("sort", [list]), do: {:ok, Enum.sort(list)}
  defp builtin("uniq", [list]), do: {:ok, Enum.uniq(list)}
  defp builtin("sum", [list]), do: {:ok, Enum.sum(list)}
  defp builtin("at", [list, index]), do: {:ok, Enum.at(list, index)}
  defp builtin("first", [list]), do: {:ok, List.first(list)}
  defp builtin("first", [list, default]), do: {:ok, List.first(list, default)}
  defp builtin("last", [list]), do: {:ok, List.last(list)}
  defp builtin("last", [list, default]), do: {:ok, List.last(list, default)}
  defp builtin("wrap", [value]), do: {:ok, List.wrap(value)}
  defp builtin("list", items), do: {:ok, items}
  defp builtin("keys", [map]) when is_map(map), do: {:ok, Map.keys(map)}
  defp builtin("values", [map]) when is_map(map), do: {:ok, Map.values(map)}
  defp builtin("drop", [map, keys]), do: {:ok, Map.drop(map, keys)}
  defp builtin("frequencies", [list]), do: {:ok, Enum.frequencies(list)}
  defp builtin("reject_nil", [list]), do: {:ok, Enum.reject(list, &is_nil/1)}
  defp builtin("only_binaries", [list]), do: {:ok, Enum.filter(list, &is_binary/1)}
  defp builtin("only_numbers", [list]), do: {:ok, Enum.filter(list, &is_number/1)}
  defp builtin("pluck", [rows, key]), do: {:ok, Enum.map(rows, &Map.get(&1, key))}
  defp builtin("pluck_count", [rows, key]), do: {:ok, Enum.map(rows, &count(&1, key))}

  defp builtin("pluck_eq", [rows, key, value]),
    do: {:ok, Enum.map(rows, &(Map.get(&1, key) == value))}

  defp builtin("pluck_path", [rows, path]), do: {:ok, Enum.map(rows, &get_in(&1, path))}

  defp builtin("pluck_first_of", [rows, keys]),
    do: {:ok, Enum.map(rows, fn row -> Enum.find_value(keys, &Map.get(row, &1)) end)}

  defp builtin("flat_list_values", [rows, key]),
    do: {:ok, Enum.flat_map(rows, &list_values(&1, key))}

  defp builtin("flat_wrap", [rows, key]),
    do: {:ok, Enum.flat_map(rows, &List.wrap(Map.get(&1, key)))}

  defp builtin("flat_map_rows", [rows, key]), do: {:ok, Enum.flat_map(rows, &map_rows(&1, key))}

  defp builtin("max_number", [rows, key]),
    do:
      {:ok,
       rows |> Enum.map(&Map.get(&1, key)) |> Enum.filter(&is_number/1) |> Enum.max(fn -> 0 end)}

  defp builtin("string_length", [value]) when is_binary(value), do: {:ok, String.length(value)}
  defp builtin("string_length", [_value]), do: {:ok, 0}
  defp builtin("field_of", [value, key]) when is_map(value), do: {:ok, Map.get(value, key)}
  defp builtin("field_of", [_value, _key]), do: {:ok, nil}
  defp builtin("pred_count", [rows, spec]), do: {:ok, Enum.count(rows, &test(spec, &1))}
  defp builtin("pred_filter", [rows, spec]), do: {:ok, Enum.filter(rows, &test(spec, &1))}
  defp builtin("pred_reject", [rows, spec]), do: {:ok, Enum.reject(rows, &test(spec, &1))}
  defp builtin("pred_find", [rows, spec]), do: {:ok, Enum.find(rows, &test(spec, &1))}
  defp builtin("fn", [spec]), do: {:ok, &test(spec, &1)}
  defp builtin("named_count", [rows, name]), do: {:ok, Enum.count(rows, &named(name, &1))}
  defp builtin("named_filter", [rows, name]), do: {:ok, Enum.filter(rows, &named(name, &1))}
  defp builtin("named_reject", [rows, name]), do: {:ok, Enum.reject(rows, &named(name, &1))}
  defp builtin("named_find", [rows, name]), do: {:ok, Enum.find(rows, &named(name, &1))}
  defp builtin("pressure", [summary, rule]), do: {:ok, pressure?(summary, rule)}

  defp builtin("embedded_observations", [contract, %{} = artifact]),
    do: {:ok, Orbital.Evidence.Observations.build(contract, artifact)}

  defp builtin("embedded_observations", [_contract, _artifact]), do: {:ok, %{}}
  defp builtin(_name, _args), do: :error

  defp get(map, key) when is_map(map), do: Map.get(map, key)
  defp get(_other, _key), do: nil

  defp named(name, row) do
    case Map.fetch(@helpers, name) do
      {:ok, {fun, 1}} -> apply(__MODULE__, fun, [row])
      _other -> raise ArgumentError, "unsupported named row predicate: #{inspect(name)}"
    end
  end

  # -- row predicates ----------------------------------------------------------------------

  @doc """
  Tests a row against a predicate spec.

  Specs: `{"eq": [key, value]}`, `{"ne": [key, value]}`, `{"gt": [key, number, default]}`,
  `{"positive": key}` (a number above zero), `{"has_key": key}`, `{"list_has": [key, value]}`,
  `{"or": [spec, spec]}`, `{"and": [spec, spec]}` and `{"always": true}`.
  """
  @spec test(map(), map()) :: boolean()
  def test(%{"eq" => [key, value]}, row), do: Map.get(row, key) == value
  def test(%{"ne" => [key, value]}, row), do: Map.get(row, key) != value
  def test(%{"gt" => [key, number, default]}, row), do: Map.get(row, key, default) > number
  def test(%{"positive" => key}, row), do: positive_number?(Map.get(row, key))
  def test(%{"has_key" => key}, row), do: Map.has_key?(row, key)
  def test(%{"list_has" => [key, value]}, row), do: is_list(row[key]) and value in row[key]
  def test(%{"or" => [a, b]}, row), do: test(a, row) or test(b, row)
  def test(%{"and" => [a, b]}, row), do: test(a, row) and test(b, row)
  def test(%{"always" => true}, _row), do: true

  # -- pressure rules ----------------------------------------------------------------------

  # A summary map shows "pressure" when any listed condition holds; rules live in
  # priv/observations/_pressure_rules.json.
  defp pressure?(summary, rule) do
    @pressure_rules |> Map.fetch!(rule) |> Enum.any?(&pressure_item?(summary, &1))
  end

  defp pressure_item?(summary, %{"positive_int" => path}) do
    {key, parent} = List.pop_at(path, -1)
    positive_integer_observation?(path_value(summary, parent) || %{}, key)
  end

  defp pressure_item?(summary, %{"nonempty" => path}) do
    case path_value(summary, path) do
      %{} = map -> map_size(map) > 0
      list when is_list(list) -> list != []
      _other -> false
    end
  end

  defp pressure_item?(summary, %{"rule" => rule}), do: pressure?(summary, rule)

  defp path_value(value, []), do: value
  defp path_value(%{} = map, [key | rest]), do: path_value(Map.get(map, key), rest)
  defp path_value(_other, _path), do: nil

  # -- row and summary helpers -------------------------------------------------------------

  def branch_ids_by_selected_status(rows) do
    rows
    |> Enum.group_by(
      fn row ->
        if Map.get(row, "selected") == true do
          "true"
        else
          "false"
        end
      end,
      &Map.get(&1, "branch_id")
    )
    |> Map.new(fn {status, ids} -> {status, ids |> Enum.reject(&is_nil/1) |> Enum.sort()} end)
  end

  def candidate_filter_candidate_id_keys(rows) when is_list(rows) do
    rows
    |> Enum.map(&Map.get(&1, "candidate_id"))
    |> Enum.reject(&is_nil/1)
    |> optional_stable_id_keys()
  end

  def candidate_filter_provenance_keys(rows, field) when is_list(rows) do
    rows
    |> Enum.flat_map(fn row ->
      case get_in(row, ["provenance", field]) do
        values when is_list(values) -> values
        value when is_binary(value) -> [value]
        _value -> []
      end
    end)
    |> optional_stable_id_keys()
  end

  def candidate_filter_provenance_rows(rows, provenance_key) when is_list(rows) do
    Enum.flat_map(rows, fn row ->
      case get_in(row, ["activity_context", "provenance", provenance_key]) do
        %{} = provenance ->
          [%{"candidate_id" => Map.get(row, "candidate_id"), "provenance" => provenance}]

        _provenance ->
          []
      end
    end)
  end

  def candidate_refresh_source_report_inputs(artifact) do
    artifact
    |> get_in(["planning", "candidate_refresh", "inputs"])
    |> List.wrap()
    |> Enum.filter(&is_binary/1)
    |> Enum.filter(&String.ends_with?(&1, ["_report", "_summary"]))
  end

  def candidate_refresh_source_report_row_count(%{} = source_reports) do
    source_reports
    |> Map.values()
    |> Enum.map(&integer_observation_value(Map.get(&1, "row_count")))
    |> Enum.reject(&is_nil/1)
    |> Enum.sum()
  end

  def capacity_pack_rows(rows) do
    Enum.filter(rows, fn row ->
      Map.get(row, "capacity_pack_status") != nil or Map.get(row, "capacity_pack_group_id") != nil or
        Map.get(row, "capacity_pack_capacity_fraction") != nil
    end)
  end

  def contact_allocation_review_row?(row) do
    row["review_status"] == "operator_review_required" or
      row["allocation_status"] in ["blocked", "deferred"] or
      row["effective_allocation_status"] == "policy_blocked"
  end

  def contact_allocation_status_blocked_row?(row) do
    reason = row["allocation_reason"]

    is_binary(reason) and
      (String.starts_with?(reason, "activity_status_") or
         String.starts_with?(reason, "approval_status_"))
  end

  defp contact_filter_branch_local_candidate_suppression_pressure?(%{} = summary) do
    positive_integer_observation?(summary, "suppressed_candidate_count") or
      map_size(Map.get(summary, "suppressed_reason_counts") || %{}) > 0 or
      map_size(Map.get(summary, "contact_ids_by_suppressed_reason") || %{}) > 0 or
      map_size(Map.get(summary, "direction_counts") || %{}) > 0 or
      list_values(summary, "directions") != [] or
      map_size(Map.get(summary, "contact_ids_by_direction") || %{}) > 0 or
      map_size(Map.get(summary, "direction_routing") || %{}) > 0
  end

  def contact_filter_branch_local_contact_filter_pressure?(%{} = summary) do
    contact_filter_branch_local_candidate_suppression_pressure?(summary) or
      contact_filter_branch_local_invalid_contact_input_pressure?(summary) or
      contact_filter_branch_local_station_suppression_pressure?(summary)
  end

  defp contact_filter_branch_local_invalid_contact_input_pressure?(%{} = summary) do
    positive_integer_observation?(summary, "invalid_contact_input_count") or
      list_values(summary, "invalid_contact_input_ids") != []
  end

  def contact_filter_branch_local_station_suppression_pressure?(%{} = summary) do
    positive_integer_observation?(summary, "station_suppression_count") or
      Enum.any?(
        [
          "station_suppression_ground_station_counts",
          "station_suppression_availability_counts",
          "station_suppression_status_counts",
          "station_suppression_contact_ids_by_ground_station",
          "station_suppression_contact_ids_by_availability",
          "station_suppression_contact_ids_by_status",
          "station_suppression_station_calendar_entry_ids_by_ground_station",
          "station_suppression_station_calendar_entry_ids_by_availability",
          "station_suppression_station_calendar_entry_ids_by_status",
          "station_suppression_station_calendar_provider_entry_ids_by_ground_station",
          "station_suppression_station_calendar_provider_entry_ids_by_availability",
          "station_suppression_station_calendar_provider_entry_ids_by_status",
          "station_suppression_station_reservation_ids_by_ground_station",
          "station_suppression_station_reservation_ids_by_availability",
          "station_suppression_station_reservation_ids_by_status"
        ],
        &(map_size(Map.get(summary, &1) || %{}) > 0)
      )
  end

  def contact_ids_by_direction_and_ground_station_id(rows) do
    rows
    |> Enum.reject(&(Map.get(&1, "direction") == nil or Map.get(&1, "ground_station_id") == nil))
    |> Enum.group_by(&Map.get(&1, "direction"))
    |> Map.new(fn {direction, direction_rows} ->
      ground_station_map =
        direction_rows
        |> group_row_ids_by_value("ground_station_id", "contact_id")
        |> sort_grouped_values()

      {to_string(direction), ground_station_map}
    end)
  end

  def count(map, key) do
    case Map.get(map, key) do
      values when is_list(values) -> length(values)
      _value -> 0
    end
  end

  def count_collection(map, key) do
    case Map.get(map, key) do
      values when is_list(values) -> length(values)
      values when is_map(values) -> map_size(values)
      _value -> 0
    end
  end

  def count_grouped_values(grouped_values) when is_map(grouped_values) do
    grouped_values
    |> Map.values()
    |> Enum.reduce(0, fn
      values, acc when is_list(values) -> acc + length(values)
      _values, acc -> acc
    end)
  end

  def count_grouped_values(_grouped_values) do
    0
  end

  def count_map_values(values) when is_map(values) do
    values |> Map.values() |> Enum.filter(&is_integer/1) |> Enum.sum()
  end

  def count_map_values(_values) do
    0
  end

  def count_rows_by_value(rows, key) do
    rows
    |> Enum.map(&(Map.get(&1, key) || "unknown"))
    |> Enum.frequencies()
    |> Map.new(fn {value, count} -> {to_string(value), count} end)
  end

  def count_rows_matching(rows, key, value) do
    Enum.count(rows, &(Map.get(&1, key) == value))
  end

  def count_rows_with_key(rows, key) do
    Enum.count(rows, &Map.has_key?(&1, key))
  end

  def count_rows_with_list_value(rows, key, value) do
    Enum.count(rows, &list_value?(&1, key, value))
  end

  def counteroffer_timing_shift_count(rows) when is_list(rows) do
    Enum.count(rows, fn row ->
      Enum.any?(
        [provider_counteroffer_start_delta_s(row), provider_counteroffer_end_delta_s(row)],
        fn value -> is_number(value) and value != 0.0 end
      )
    end)
  end

  def first_map_value(rows, key) when is_list(rows) do
    rows
    |> Enum.find(&is_map/1)
    |> then(
      &if is_map(&1) do
        Map.get(&1, key)
      end
    )
  end

  def group_row_ids_by_nested_value(rows, value_path, id_key) do
    rows
    |> Enum.reject(&(get_in(&1, value_path) == nil))
    |> Enum.group_by(&get_in(&1, value_path), &Map.get(&1, id_key))
    |> Map.new(fn {value, ids} ->
      {to_string(value), ids |> Enum.reject(&is_nil/1) |> Enum.sort()}
    end)
  end

  def group_row_ids_by_present_value(rows, value_key, id_key) do
    rows
    |> Enum.reject(&(Map.get(&1, value_key) == nil))
    |> Enum.group_by(&Map.get(&1, value_key), &Map.get(&1, id_key))
    |> Map.new(fn {value, ids} -> {to_string(value), Enum.reject(ids, &is_nil/1)} end)
  end

  def group_row_ids_by_value(rows, value_key, id_key) do
    rows
    |> Enum.group_by(
      &(Map.get(&1, value_key) || "unknown"),
      &Map.get(&1, id_key)
    )
    |> Map.new(fn {value, ids} -> {to_string(value), Enum.reject(ids, &is_nil/1)} end)
  end

  def group_row_list_ids_by_list_value(rows, value_key, id_key) do
    rows
    |> Enum.flat_map(fn row ->
      values = list_values(row, value_key)
      ids = list_values(row, id_key)

      for value <- values, id <- ids do
        {to_string(value), to_string(id)}
      end
    end)
    |> Enum.group_by(fn {value, _id} -> value end, fn {_value, id} -> id end)
    |> Map.new(fn {value, ids} -> {value, ids |> Enum.uniq() |> Enum.sort()} end)
  end

  def group_row_list_ids_by_value(rows, value_key, id_key) do
    rows
    |> Enum.group_by(&(Map.get(&1, value_key) || "unknown"), &List.wrap(Map.get(&1, id_key)))
    |> Map.new(fn {value, id_lists} ->
      ids =
        id_lists
        |> List.flatten()
        |> Enum.reject(&is_nil/1)
        |> Enum.map(&to_string/1)
        |> Enum.uniq()
        |> Enum.sort()

      {to_string(value), ids}
    end)
  end

  def identity_matches_plan_id?(id, plan_id) when is_binary(id) and is_binary(plan_id) do
    id == "campaign_plan_search_trace:#{plan_id}"
  end

  def identity_matches_plan_id?(_id, _plan_id) do
    false
  end

  defp integer_observation_value(value) when is_integer(value) do
    value
  end

  defp integer_observation_value(value) when is_float(value) do
    trunc(value)
  end

  defp integer_observation_value(value) when is_binary(value) do
    case Integer.parse(String.trim(value)) do
      {integer, ""} -> integer
      _parse_error -> nil
    end
  end

  defp integer_observation_value(_value) do
    nil
  end

  def integrity_row_ids_by_issue_type(rows, id_key) do
    rows
    |> Enum.flat_map(fn row ->
      row
      |> list_values("timeline_integrity_issue_types")
      |> Enum.map(fn issue_type -> {issue_type, Map.get(row, id_key)} end)
    end)
    |> Enum.group_by(fn {issue_type, _id} -> issue_type end, fn {_issue_type, id} -> id end)
    |> Map.new(fn {issue_type, ids} -> {to_string(issue_type), Enum.reject(ids, &is_nil/1)} end)
  end

  def joined_row_values(rows, key, predicate) when is_list(rows) do
    rows
    |> Enum.filter(predicate)
    |> Enum.map(&Map.get(&1, key))
    |> Enum.reject(&is_nil/1)
    |> Enum.uniq()
    |> Enum.sort()
    |> Enum.join("|")
  end

  def joined_subsystem_state_keys(rows) when is_list(rows) do
    rows
    |> Enum.map(fn row ->
      subsystem = Map.get(row, "subsystem")
      state = Map.get(row, "state")

      if is_nil(subsystem) or is_nil(state) do
        nil
      else
        "#{subsystem}:#{state}"
      end
    end)
    |> Enum.reject(&is_nil/1)
    |> Enum.join("|")
  end

  def lifecycle_summary_review_activity_keys(rows) do
    rows
    |> Enum.flat_map(fn row ->
      [
        Map.get(row, "activity_id"),
        Map.get(row, "planned_activity_id"),
        Map.get(row, "realized_activity_id")
      ] ++ list_values(row, "planned_activity_ids") ++ list_values(row, "realized_activity_ids")
    end)
    |> Enum.reject(&is_nil/1)
    |> Enum.uniq()
    |> Enum.sort()
    |> Enum.join("|")
  end

  def lifecycle_summary_timeline_ids_by_list_value(rows, value_key) do
    rows
    |> Enum.flat_map(fn row ->
      timeline_id = Map.get(row, "timeline_id")

      if is_binary(timeline_id) do
        row |> list_values(value_key) |> Enum.map(&{&1, timeline_id})
      else
        []
      end
    end)
    |> Enum.group_by(fn {value, _timeline_id} -> to_string(value) end, fn {_value, timeline_id} ->
      timeline_id
    end)
  end

  def lifecycle_summary_timeline_keys(rows, predicate) do
    rows
    |> Enum.filter(predicate)
    |> Enum.map(&Map.get(&1, "timeline_id"))
    |> Enum.reject(&is_nil/1)
    |> Enum.uniq()
    |> Enum.sort()
    |> Enum.join("|")
  end

  defp link_capacity_actual_requirement_status_pressure?(%{} = summary, key) do
    summary
    |> Map.get(key, %{})
    |> Enum.any?(fn {status, values} ->
      String.starts_with?(to_string(status), "actual_") and List.wrap(values) != []
    end)
  end

  def link_capacity_branch_local_actual_throughput_pressure?(%{} = summary) do
    positive_integer_observation?(summary, "actual_throughput_row_count") or
      map_size(Map.get(summary, "actual_throughput_contact_id_counts") || %{}) > 0 or
      list_values(summary, "actual_throughput_contact_ids") != [] or
      list_values(summary, "actual_throughput_source_window_ids") != [] or
      list_values(summary, "actual_throughput_station_calendar_entry_ids") != [] or
      list_values(summary, "actual_throughput_station_calendar_provider_entry_ids") != [] or
      link_capacity_actual_requirement_status_pressure?(
        summary,
        "contact_ids_by_requirement_status"
      ) or
      link_capacity_actual_requirement_status_pressure?(
        summary,
        "source_window_ids_by_requirement_status"
      ) or
      link_capacity_actual_requirement_status_pressure?(
        summary,
        "station_calendar_entry_ids_by_requirement_status"
      ) or
      link_capacity_actual_requirement_status_pressure?(
        summary,
        "station_calendar_provider_entry_ids_by_requirement_status"
      )
  end

  def link_capacity_branch_local_capacity_adjusted_throughput_pressure?(%{} = summary) do
    positive_integer_observation?(summary, "capacity_adjusted_throughput_row_count") or
      positive_number?(Map.get(summary, "capacity_adjusted_throughput_mb_total")) or
      positive_number?(Map.get(summary, "selected_capacity_adjusted_throughput_mb_total")) or
      positive_number?(Map.get(summary, "unused_capacity_adjusted_throughput_mb_total")) or
      map_size(Map.get(summary, "capacity_adjusted_throughput_mb_by_ground_station") || %{}) > 0 or
      map_size(
        Map.get(summary, "selected_capacity_adjusted_throughput_mb_by_ground_station") || %{}
      ) > 0 or
      map_size(
        Map.get(summary, "unused_capacity_adjusted_throughput_mb_by_ground_station") || %{}
      ) >
        0 or map_size(Map.get(summary, "capacity_adjusted_throughput_mb_by_direction") || %{}) > 0 or
      map_size(Map.get(summary, "selected_capacity_adjusted_throughput_mb_by_direction") || %{}) >
        0 or
      map_size(Map.get(summary, "unused_capacity_adjusted_throughput_mb_by_direction") || %{}) > 0
  end

  defp link_capacity_branch_local_downlink_shortfall_pressure?(%{} = summary) do
    positive_integer_observation?(summary, "selected_shortfall_row_count") or
      positive_integer_observation?(summary, "actual_shortfall_row_count") or
      map_size(Map.get(summary, "downlink_requirement_status_counts") || %{}) > 0 or
      map_size(Map.get(summary, "contact_ids_by_requirement_status") || %{}) > 0 or
      map_size(Map.get(summary, "source_window_ids_by_requirement_status") || %{}) > 0 or
      map_size(Map.get(summary, "station_calendar_entry_ids_by_requirement_status") || %{}) > 0 or
      map_size(
        Map.get(summary, "station_calendar_provider_entry_ids_by_requirement_status") || %{}
      ) >
        0
  end

  def link_capacity_branch_local_link_capacity_pressure?(%{} = summary) do
    link_capacity_branch_local_capacity_adjusted_throughput_pressure?(summary) or
      link_capacity_branch_local_downlink_shortfall_pressure?(summary) or
      link_capacity_branch_local_actual_throughput_pressure?(summary) or
      map_size(Map.get(summary, "ground_station_counts") || %{}) > 0 or
      map_size(Map.get(summary, "direction_counts") || %{}) > 0 or
      list_values(summary, "directions") != [] or
      map_size(Map.get(summary, "spacecraft_counts") || %{}) > 0 or
      map_size(Map.get(summary, "contact_ids_by_direction") || %{}) > 0 or
      map_size(Map.get(summary, "source_window_ids_by_direction") || %{}) > 0 or
      map_size(Map.get(summary, "station_calendar_entry_ids_by_direction") || %{}) > 0 or
      map_size(Map.get(summary, "station_calendar_provider_entry_ids_by_direction") || %{}) > 0 or
      map_size(Map.get(summary, "direction_routing") || %{}) > 0 or
      map_size(Map.get(summary, "contact_ids_by_ground_station") || %{}) > 0 or
      map_size(Map.get(summary, "source_window_ids_by_ground_station") || %{}) > 0 or
      map_size(Map.get(summary, "station_calendar_entry_ids_by_ground_station") || %{}) > 0 or
      map_size(Map.get(summary, "station_calendar_provider_entry_ids_by_ground_station") || %{}) >
        0 or
      map_size(Map.get(summary, "contact_ids_by_spacecraft") || %{}) > 0 or
      map_size(Map.get(summary, "source_window_ids_by_spacecraft") || %{}) > 0 or
      map_size(Map.get(summary, "station_calendar_entry_ids_by_spacecraft") || %{}) > 0 or
      map_size(Map.get(summary, "station_calendar_provider_entry_ids_by_spacecraft") || %{}) > 0 or
      map_size(Map.get(summary, "selected_contact_id_counts") || %{}) > 0 or
      list_values(summary, "selected_contact_ids") != [] or
      list_values(summary, "selected_source_window_ids") != [] or
      list_values(summary, "selected_station_calendar_entry_ids") != [] or
      list_values(summary, "selected_station_calendar_provider_entry_ids") != []
  end

  def link_capacity_station_count(rows) do
    rows
    |> Enum.map(&Map.get(&1, "ground_station_id"))
    |> Enum.reject(&is_nil/1)
    |> Enum.uniq()
    |> length()
  end

  defp list_value?(row, key, value) do
    case Map.get(row, key) do
      values when is_list(values) -> value in values
      _values -> false
    end
  end

  def list_value_counts(values) when is_list(values) do
    values |> Enum.frequencies() |> Map.new(fn {value, count} -> {to_string(value), count} end)
  end

  def list_value_counts(_values) do
    %{}
  end

  def list_values(map, key) do
    case Map.get(map, key) do
      values when is_list(values) -> values
      _values -> []
    end
  end

  def map_field(map, key) do
    case Map.get(map, key) do
      value when is_map(value) -> value
      _value -> %{}
    end
  end

  def map_rows(map, key) do
    case Map.get(map, key) do
      rows when is_list(rows) -> Enum.filter(rows, &is_map/1)
      _rows -> []
    end
  end

  def map_value(map, key) do
    case Map.get(map, key) do
      value when is_map(value) -> value
      _value -> %{}
    end
  end

  def max_numeric(rows, key) do
    rows
    |> Enum.map(&Map.get(&1, key))
    |> Enum.filter(&is_number/1)
    |> case do
      [] -> 0.0
      values -> Enum.max(values)
    end
  end

  def merge_row_count_maps(rows, key) do
    rows
    |> Enum.map(&Map.get(&1, key))
    |> Enum.filter(&is_map/1)
    |> Enum.reduce(%{}, fn count_map, acc ->
      Enum.reduce(count_map, acc, fn
        {count_key, count_value}, acc when is_integer(count_value) and count_value >= 0 ->
          Map.update(acc, to_string(count_key), count_value, &(&1 + count_value))

        {_count_key, _count_value}, acc ->
          acc
      end)
    end)
  end

  def min_numeric(rows, key) do
    rows
    |> Enum.map(&Map.get(&1, key))
    |> Enum.filter(&is_number/1)
    |> case do
      [] -> nil
      values -> Enum.min(values)
    end
  end

  def nested_row_value_counts(rows, path) when is_list(rows) and is_list(path) do
    rows
    |> Enum.map(&get_in(&1, path))
    |> Enum.reject(&is_nil/1)
    |> Enum.frequencies()
    |> Map.new(fn {value, count} -> {to_string(value), count} end)
  end

  def normalize_optional_string(value) when value in [nil, ""] do
    nil
  end

  def normalize_optional_string(value) do
    to_string(value)
  end

  defp numeric_count(report, field) when is_map(report) do
    case Map.get(report, field) do
      value when is_integer(value) and value >= 0 -> value
      value when is_float(value) and value >= 0 -> trunc(value)
      _value -> 0
    end
  end

  defp numeric_count(_report, _field) do
    0
  end

  def numeric_delta(end_value, start_value)
      when is_number(end_value) and is_number(start_value) do
    end_value - start_value
  end

  def numeric_delta(_end_value, _start_value) do
    nil
  end

  defp numeric_observation_value(value) when is_integer(value) do
    value * 1.0
  end

  defp numeric_observation_value(value) when is_float(value) do
    value
  end

  defp numeric_observation_value(value) when is_binary(value) do
    case Float.parse(String.trim(value)) do
      {number, ""} -> number
      _parse_error -> nil
    end
  end

  defp numeric_observation_value(_value) do
    nil
  end

  def numeric_value_count(rows, key) do
    Enum.count(rows, &is_number(Map.get(&1, key)))
  end

  def objective_gap_branch_local_gap_pressure?(summaries, key) when is_list(summaries) do
    Enum.any?(summaries, &positive_integer_observation?(&1, key))
  end

  def objective_gap_branch_local_objective_gap_pressure?(
        %{} = satisfaction_summary,
        %{} = tradeoff_summary,
        %{} = score_term_summary
      ) do
    objective_gap_branch_local_gap_pressure?([satisfaction_summary], "gap_row_count") or
      objective_gap_branch_local_gap_pressure?(
        [tradeoff_summary, score_term_summary],
        "downlink_gap_row_count"
      ) or
      objective_gap_branch_local_gap_pressure?(
        [tradeoff_summary, score_term_summary],
        "target_gap_row_count"
      ) or
      objective_gap_branch_local_gap_pressure?(
        [tradeoff_summary, score_term_summary],
        "collection_latency_gap_row_count"
      ) or objective_gap_branch_local_objective_status_pressure?(satisfaction_summary) or
      objective_gap_branch_local_score_term_pressure?(score_term_summary) or
      objective_gap_branch_local_routing_pressure?([
        satisfaction_summary,
        tradeoff_summary,
        score_term_summary
      ])
  end

  defp objective_gap_branch_local_objective_status_pressure?(%{} = summary) do
    map_size(Map.get(summary, "status_counts") || %{}) > 0 or
      map_size(Map.get(summary, "objective_type_counts") || %{}) > 0
  end

  def objective_gap_branch_local_routing_pressure?(summaries) when is_list(summaries) do
    Enum.any?(summaries, fn summary ->
      map_size(Map.get(summary, "ground_station_counts") || %{}) > 0 or
        map_size(Map.get(summary, "target_counts") || %{}) > 0 or
        map_size(Map.get(summary, "collection_counts") || %{}) > 0 or
        map_size(Map.get(summary, "source_activity_id_counts") || %{}) > 0
    end)
  end

  defp objective_gap_branch_local_score_term_pressure?(%{} = summary) do
    map_size(Map.get(summary, "term_key_counts") || %{}) > 0
  end

  def operational_timeline_row_ids_by_integrity_status(rows) do
    rows
    |> Enum.group_by(
      &(Map.get(&1, "timeline_integrity_status") || "none"),
      &Map.get(&1, "id")
    )
    |> Map.new(fn {value, ids} -> {to_string(value), Enum.reject(ids, &is_nil/1)} end)
  end

  def optional_row_id_keys(rows, key) when is_list(rows) do
    rows |> Enum.map(&Map.get(&1, key)) |> Enum.reject(&is_nil/1) |> optional_stable_id_keys()
  end

  def optional_stable_id_keys([]) do
    nil
  end

  def optional_stable_id_keys(values) do
    stable_id_keys(values)
  end

  def pareto_ids_by_frontier_status(rows) do
    rows
    |> Enum.group_by(
      fn row ->
        if Map.get(row, "frontier") == true do
          "true"
        else
          "false"
        end
      end,
      &Map.get(&1, "id")
    )
    |> Map.new(fn {status, ids} -> {status, ids |> Enum.reject(&is_nil/1) |> Enum.sort()} end)
  end

  def positive_integer_observation?(%{} = summary, key) do
    case integer_observation_value(Map.get(summary, key)) do
      value when is_integer(value) -> value > 0
      _value -> false
    end
  end

  defp positive_number?(value) do
    is_number(value) and value > 0.0
  end

  def provider_counteroffer_end_delta_s(row) when is_map(row) do
    numeric_delta(row["provider_counteroffer_ends_at_s"], row["ends_at_s"])
  end

  def provider_counteroffer_end_delta_s(_row) do
    nil
  end

  def provider_counteroffer_start_delta_s(row) when is_map(row) do
    numeric_delta(row["provider_counteroffer_starts_at_s"], row["starts_at_s"])
  end

  def provider_counteroffer_start_delta_s(_row) do
    nil
  end

  def provider_reservation_no_request_rows(rows, request_rows, review_rows) do
    candidate_contact_ids =
      (request_rows ++ review_rows) |> Enum.map(&Map.get(&1, "contact_id")) |> MapSet.new()

    Enum.reject(rows, &(Map.get(&1, "contact_id") in candidate_contact_ids))
  end

  def refresh_budget_branch_local_budget_pressure?(%{} = summary) do
    refresh_budget_branch_local_dropped_candidate_pressure?(summary) or
      refresh_budget_branch_local_invalid_limit_pressure?(summary) or
      refresh_budget_branch_local_candidate_limit_applied?(summary)
  end

  def refresh_budget_branch_local_candidate_limit_applied?(%{} = summary) do
    input_candidate_count =
      integer_observation_value(Map.get(summary, "input_candidate_count")) || 0

    kept_candidate_count =
      integer_observation_value(Map.get(summary, "kept_candidate_count")) || 0

    refresh_budget_branch_local_dropped_candidate_pressure?(summary) or
      (input_candidate_count > 0 and kept_candidate_count < input_candidate_count)
  end

  defp refresh_budget_branch_local_dropped_candidate_pressure?(%{} = summary) do
    positive_integer_observation?(summary, "dropped_candidate_count") or
      list_values(summary, "dropped_candidate_ids") != []
  end

  defp refresh_budget_branch_local_invalid_limit_pressure?(%{} = summary) do
    positive_integer_observation?(summary, "invalid_candidate_limit_policy_count") or
      map_size(Map.get(summary, "invalid_candidate_limit_policy_reason_counts") || %{}) > 0
  end

  def reject_empty_grouped_values(grouped_values) do
    grouped_values |> Enum.reject(fn {_key, values} -> values == [] end) |> Map.new()
  end

  def reservation_hold_status_count(affected_contacts) when is_list(affected_contacts) do
    Enum.count(
      affected_contacts,
      &(Map.get(&1, "station_reservation_status") == "tentative_hold")
    )
  end

  def resource_projection_battery_handoff_count(rows) do
    Enum.count(rows, fn row ->
      Map.get(row, "source_review_type") == "resource_projection_review" or
        Map.get(row, "review_type") == "resource_projection_review"
    end)
    |> min(count_rows_with_key(rows, "total_battery_energy_consumed_wh"))
  end

  def resource_projection_pressure_row?(row) do
    case Map.get(row, "resource_pressure_types") do
      types when is_list(types) -> types != []
      _types -> false
    end
  end

  def row_value_counts(rows, key) when is_list(rows) do
    rows
    |> Enum.map(&Map.get(&1, key))
    |> Enum.reject(&is_nil/1)
    |> Enum.frequencies()
    |> Map.new(fn {value, count} -> {to_string(value), count} end)
  end

  def safety_case_evidence_by_contract(artifact, contract) do
    artifact
    |> Map.get("evidence", [])
    |> List.wrap()
    |> Enum.find(%{}, &(&1["schema_contract"] == contract))
  end

  def schema_validation_batch_report_status_count(reports, status) when is_list(reports) do
    reports
    |> Enum.count(&(get_in(&1, ["report", "status"]) == status))
  end

  def semantic_change_reasons(new_candidates, invalidated_candidates) do
    (new_candidates ++ invalidated_candidates)
    |> Enum.flat_map(&list_values(&1, "semantic_change_reasons"))
  end

  def sort_grouped_values(grouped_values) do
    Map.new(grouped_values, fn {key, values} -> {key, Enum.sort(values)} end)
  end

  def source_review_battery_handoff_count(rows) do
    Enum.count(rows, fn row ->
      source_review_row = Map.get(row, "source_review_row")

      is_map(source_review_row) and
        Map.get(source_review_row, "review_type") == "resource_projection_review" and
        is_number(Map.get(source_review_row, "total_battery_energy_consumed_wh"))
    end)
  end

  def stable_id_keys(values) when is_list(values) do
    values |> Enum.map(&to_string/1) |> Enum.uniq() |> Enum.sort() |> Enum.join("|")
  end

  def stable_row_id_keys(rows, key) do
    rows |> Enum.map(&Map.get(&1, key)) |> Enum.reject(&is_nil/1) |> stable_id_keys()
  end

  def stable_row_list_id_keys(rows, key) do
    rows
    |> Enum.flat_map(&List.wrap(Map.get(&1, key)))
    |> Enum.reject(&is_nil/1)
    |> stable_id_keys()
  end

  def stale_reservation_hold_count(affected_contacts) when is_list(affected_contacts) do
    Enum.count(affected_contacts, fn contact ->
      starts_at_s = Map.get(contact, "starts_at_s")
      expires_at_s = Map.get(contact, "station_reservation_expires_at_s")

      is_number(starts_at_s) and is_number(expires_at_s) and expires_at_s < starts_at_s and
        Map.get(contact, "station_reservation_status") == "tentative_hold"
    end)
  end

  defp station_calendar_branch_local_affected_contact_pressure?(%{} = summary) do
    positive_integer_observation?(summary, "affected_contact_count") or
      list_values(summary, "affected_contact_ids") != [] or
      map_size(Map.get(summary, "affected_contact_ground_station_counts") || %{}) > 0 or
      map_size(Map.get(summary, "direction_counts") || %{}) > 0
  end

  defp station_calendar_branch_local_provider_contention_pressure?(%{} = summary) do
    positive_integer_observation?(summary, "provider_calendar_contention_group_count") or
      list_values(summary, "provider_calendar_contention_group_ids") != [] or
      list_values(summary, "provider_calendar_contention_source_entry_ids") != [] or
      list_values(summary, "provider_calendar_contention_provider_entry_ids") != [] or
      map_size(Map.get(summary, "provider_calendar_contention_provider_counts") || %{}) > 0 or
      map_size(Map.get(summary, "provider_calendar_contention_ground_station_counts") || %{}) > 0 or
      map_size(Map.get(summary, "provider_calendar_contention_direction_counts") || %{}) > 0
  end

  def station_calendar_branch_local_station_availability_pressure?(%{} = summary) do
    minimum_provider_contention_capacity_fraction =
      numeric_observation_value(
        Map.get(summary, "provider_calendar_contention_minimum_capacity_fraction")
      ) || 0.0

    map_size(Map.get(summary, "station_calendar_status_counts") || %{}) > 0 or
      map_size(Map.get(summary, "affected_contact_availability_counts") || %{}) > 0 or
      list_values(summary, "station_capacity_fractions") != [] or
      minimum_provider_contention_capacity_fraction > 0.0
  end

  def station_calendar_branch_local_station_calendar_pressure?(%{} = summary) do
    station_calendar_branch_local_affected_contact_pressure?(summary) or
      station_calendar_branch_local_provider_contention_pressure?(summary) or
      station_calendar_branch_local_station_availability_pressure?(summary)
  end

  def station_pressure_rows(rows) do
    Enum.filter(rows, fn row ->
      Map.get(row, "station_availability") != nil or
        Map.get(row, "station_calendar_precedence_availability") != nil or
        Map.get(row, "station_calendar_precedence_rank") != nil
    end)
  end

  def station_reservation_ids(affected_contacts) when is_list(affected_contacts) do
    affected_contacts
    |> Enum.flat_map(fn contact ->
      List.wrap(Map.get(contact, "station_reservation_id")) ++
        list_values(contact, "station_calendar_reservation_ids")
    end)
    |> Enum.reject(&is_nil/1)
    |> Enum.map(&to_string/1)
    |> Enum.uniq()
    |> Enum.sort()
  end

  def station_reservation_ids_by_match_status(affected_contacts)
      when is_list(affected_contacts) do
    affected_contacts
    |> Enum.reject(&(Map.get(&1, "station_reservation_match_status") == nil))
    |> Enum.group_by(
      &Map.get(&1, "station_reservation_match_status"),
      fn contact -> contact |> station_reservation_ids_from_contact() |> List.wrap() end
    )
    |> Map.new(fn {status, ids} -> {to_string(status), ids |> List.flatten() |> Enum.uniq()} end)
  end

  defp station_reservation_ids_from_contact(contact) do
    List.wrap(Map.get(contact, "station_reservation_id")) ++
      list_values(contact, "station_calendar_reservation_ids")
  end

  def station_reservation_status_counts(affected_contacts) when is_list(affected_contacts) do
    affected_contacts
    |> Enum.flat_map(fn contact ->
      List.wrap(Map.get(contact, "station_reservation_status")) ++
        list_values(contact, "station_calendar_reservation_statuses")
    end)
    |> Enum.reject(&is_nil/1)
    |> list_value_counts()
  end

  def sum_list_counts(rows, key) do
    rows |> Enum.map(&count(&1, key)) |> Enum.sum()
  end

  def sum_numeric(rows, key) when is_list(rows) do
    rows |> Enum.map(&Map.get(&1, key)) |> Enum.filter(&is_number/1) |> Enum.sum()
  end

  def sum_rows_numeric(rows, key) do
    rows |> Enum.map(&numeric_count(&1, key)) |> Enum.sum()
  end

  def unique_list_value_count(rows, key) do
    rows
    |> Enum.flat_map(&List.wrap(Map.get(&1, key)))
    |> Enum.reject(&is_nil/1)
    |> Enum.uniq()
    |> length()
  end

  def unique_row_values(rows, key) do
    rows |> Enum.map(&Map.get(&1, key)) |> Enum.reject(&is_nil/1) |> Enum.uniq() |> Enum.sort()
  end

  def unique_value_count(rows, key) do
    rows |> Enum.map(&Map.get(&1, key)) |> Enum.reject(&is_nil/1) |> Enum.uniq() |> length()
  end

  def valid_id?(value, prefix) when is_binary(value) do
    String.starts_with?(value, prefix) and byte_size(value) == byte_size(prefix) + 64 and
      value |> binary_part(byte_size(prefix), 64) |> Orbital.Artifact.Patterns.sha256?()
  end

  def valid_id?(_value, _prefix) do
    false
  end

  def vector_magnitude(values) when is_list(values) do
    values |> Enum.filter(&is_number/1) |> Enum.map(&(&1 * &1)) |> Enum.sum() |> :math.sqrt()
  end
end
