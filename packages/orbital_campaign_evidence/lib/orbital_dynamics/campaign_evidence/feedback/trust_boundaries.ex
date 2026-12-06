defmodule OrbitalDynamics.CampaignEvidence.Feedback.TrustBoundaries do
  @moduledoc """
  Trust-boundary handling shared by every operational-feedback profile.

  Two jobs, both pure:

  * `report_boundaries/2` reads the trust boundaries declared by an upstream report, with the
    row paths searched per report kind declared as data (`@row_paths`);
  * the field/key boundary maps (`%{field => %{key => boundary | [boundary]}}`) the planner
    attaches to feedback sources: summarising, inferring, merging and resolving per event.
  """

  alias Orbital.Artifact.Encoding

  @report_paths [["trust_boundary"], ["provenance", "trust_boundary"]]

  @activity_context ["activity_context", "source_activity_context", "import_activity_context"]

  # Paths searched in every row of a report of the kind (a path ending in `trust_boundary`).
  @row_paths %{
    timeline_feedback: [
      ["realized_trust_boundary"],
      ["trust_boundary"],
      ["realized_provenance", "trust_boundary"]
    ],
    operational_timeline:
      [
        ["trust_boundary"],
        ["provenance", "trust_boundary"],
        ["resource_provenance", "trust_boundary"]
      ] ++
        Enum.flat_map(@activity_context, fn context ->
          [
            [context, "trust_boundary"],
            [context, "provenance", "trust_boundary"],
            [context, "resource_provenance", "trust_boundary"]
          ]
        end) ++
        [
          ["source_operational_timeline", "trust_boundary"],
          ["source_operational_timeline", "provenance", "trust_boundary"]
        ],
    timeline_diff: [
      ["source_trust_boundary"],
      ["trust_boundary"],
      ["source_activity_context", "trust_boundary"],
      ["source_activity_context", "provenance", "trust_boundary"]
    ],
    command_window: [
      ["trust_boundary"],
      ["provenance", "trust_boundary"],
      ["activity_context", "trust_boundary"],
      ["source_activity_context", "trust_boundary"],
      ["source_command_window", "trust_boundary"],
      ["source_command_window", "provenance", "trust_boundary"]
    ],
    maneuver_review: [
      ["trust_boundary"],
      ["provenance", "trust_boundary"],
      ["source_recommendation", "trust_boundary"],
      ["source_recommendation", "provenance", "trust_boundary"],
      ["source_maneuver_review", "trust_boundary"],
      ["source_maneuver_review", "provenance", "trust_boundary"]
    ]
  }

  # --- report-level boundaries ---------------------------------------------

  @doc "Sorted, unique, non-empty boundary strings of any nesting of values."
  def normalize(values) do
    values
    |> List.wrap()
    |> List.flatten()
    |> Enum.map(&Encoding.encode_value/1)
    |> Enum.filter(&(is_binary(&1) and &1 != ""))
    |> Enum.uniq()
    |> Enum.sort()
  end

  @doc """
  Boundaries declared by a report (or a list of reports) of one kind: `:timeline_feedback`,
  `:operational_timeline`, `:timeline_diff`, `:command_window` or `:maneuver_review`.
  """
  def report_boundaries(reports, kind) when is_list(reports) do
    reports |> Enum.flat_map(&report_boundaries(&1, kind)) |> normalize()
  end

  def report_boundaries(
        %{"operational_feedback_provenance" => %{"sources" => sources}} = report,
        :timeline_feedback
      )
      when is_list(sources) do
    (Enum.flat_map(sources, &List.wrap(Map.get(&1, "trust_boundaries"))) ++
       paths(report, @report_paths))
    |> normalize()
  end

  def report_boundaries(%{"rows" => rows} = report, kind) when is_list(rows) do
    row_paths = Map.fetch!(@row_paths, kind)

    (Enum.flat_map(rows, &paths(Encoding.stringify_keys(&1), row_paths)) ++
       paths(report, @report_paths))
    |> normalize()
  end

  def report_boundaries(_report, _kind), do: []

  @doc "Puts `trust_boundary` on feedback when exactly one boundary is declared by the `{path, report}` entries."
  def put_single(feedback, entries, kind) do
    case entries
         |> Enum.flat_map(fn {_path, report} -> report_boundaries(report, kind) end)
         |> normalize() do
      [trust_boundary] -> Map.put_new(feedback, "trust_boundary", trust_boundary)
      _boundaries -> feedback
    end
  end

  @doc "Boundaries of `{path, feedback, boundary}` result-artifact sources."
  def source_boundaries(sources) when is_list(sources) do
    sources |> Enum.map(fn {_path, _feedback, boundary} -> boundary end) |> normalize()
  end

  def source_boundaries(_sources), do: []

  def put_source_boundary(feedback, sources) do
    case source_boundaries(sources) do
      [trust_boundary] -> Map.put_new(feedback, "trust_boundary", trust_boundary)
      _boundaries -> feedback
    end
  end

  defp paths(map, paths), do: Enum.map(paths, &get_in(map, &1))

  # --- planner source summaries ----------------------------------------------

  @doc "Boundaries declared by one realized activity."
  def activity_boundaries(%{} = activity) do
    activity
    |> paths([
      ["trust_boundary"],
      ["trust_boundaries"],
      ["provenance", "trust_boundary"],
      ["provenance", "trust_boundaries"]
    ])
    |> List.flatten()
    |> Enum.filter(&(is_binary(&1) and &1 != ""))
  end

  def activity_boundaries(_activity), do: []

  @doc "Declared/missing summary of a feedback source's boundaries."
  def source_summary(%{} = source) do
    source = Encoding.stringify_keys(source)

    trust_boundary =
      Map.get(source, "trust_boundary") || get_in(source, ["provenance", "trust_boundary"])

    feedback_trust_boundaries =
      case Map.get(source, "feedback_trust_boundaries") ||
             get_in(source, ["provenance", "feedback_trust_boundaries"]) do
        %{} = boundaries -> Encoding.stringify_keys(boundaries)
        _boundaries -> nil
      end

    trust_boundaries =
      normalize([
        trust_boundary,
        Map.get(source, "trust_boundaries"),
        get_in(source, ["provenance", "trust_boundaries"]),
        boundary_values(feedback_trust_boundaries)
      ])

    singular =
      case {trust_boundary, trust_boundaries} do
        {boundary, _boundaries} when is_binary(boundary) and boundary != "" -> boundary
        {_boundary, [single]} -> single
        _other -> nil
      end

    %{
      "trust_boundary_status" => if(trust_boundaries == [], do: "missing", else: "declared"),
      "trust_boundary" => singular,
      "trust_boundaries" => if(trust_boundaries == [], do: nil, else: trust_boundaries),
      "feedback_trust_boundaries" => feedback_trust_boundaries
    }
  end

  @doc "Every boundary of a field/key boundary map."
  def boundary_values(%{} = feedback_trust_boundaries) do
    feedback_trust_boundaries
    |> Encoding.stringify_keys()
    |> Enum.flat_map(fn
      {_field, %{} = key_boundaries} ->
        Enum.flat_map(key_boundaries, fn {_key, values} -> List.wrap(values) end)

      {_field, values} ->
        List.wrap(values)
    end)
    |> normalize()
  end

  def boundary_values(_feedback_trust_boundaries), do: []

  @doc "Boundaries of a provenance map and its sources."
  def provenance_boundaries(%{} = provenance) do
    provenance = Encoding.stringify_keys(provenance)

    nested =
      provenance
      |> Map.get("sources", [])
      |> List.wrap()
      |> Enum.flat_map(fn
        %{} = source ->
          paths(Encoding.stringify_keys(source), [["trust_boundary"], ["trust_boundaries"]])

        _source ->
          []
      end)

    normalize(paths(provenance, [["trust_boundary"], ["trust_boundaries"]]) ++ nested)
  end

  def provenance_boundaries(_provenance), do: []

  @doc "Field/key boundary map inferred from one declared boundary applied to every normalized entry."
  def inferred_boundaries(%{} = feedback) do
    feedback = Encoding.stringify_keys(feedback)

    trust_boundary =
      Map.get(feedback, "trust_boundary") || get_in(feedback, ["provenance", "trust_boundary"])

    if is_binary(trust_boundary) and trust_boundary != "" do
      feedback
      |> OrbitalDynamics.CampaignEvidence.Feedback.Normalization.normalize()
      |> Enum.filter(fn {_field, values} -> is_map(values) and map_size(values) > 0 end)
      |> Map.new(fn {field, values} ->
        {field, Map.new(Map.keys(values), &{&1, [trust_boundary]})}
      end)
    else
      %{}
    end
  end

  def inferred_boundaries(_feedback), do: %{}

  # --- field/key boundary maps -------------------------------------------------

  @doc "Adds boundaries for a field/key (nil keys become `\"default\"`), keeping them sorted and unique."
  def put_boundary(boundaries, field, key, trust_boundaries) do
    encoded_key = Encoding.encode_value(key) || "default"

    Map.update(boundaries, field, %{encoded_key => trust_boundaries}, fn field_boundaries ->
      Map.update(field_boundaries, encoded_key, trust_boundaries, fn existing ->
        Enum.sort(Enum.uniq(List.wrap(existing) ++ trust_boundaries))
      end)
    end)
  end

  @doc "Like `put_boundary/4` for one boundary, skipped when `include?` is false or the key is blank."
  def put_timeline_boundary(boundaries, _field, _key, _trust_boundary, false), do: boundaries

  def put_timeline_boundary(boundaries, _field, key, _trust_boundary, _include?)
      when key in [nil, ""], do: boundaries

  def put_timeline_boundary(boundaries, field, key, trust_boundary, _include?),
    do: put_boundary(boundaries, field, key, [trust_boundary])

  def merge_maps(boundary_maps) do
    boundary_maps
    |> List.wrap()
    |> Enum.filter(&is_map/1)
    |> Enum.reduce(%{}, fn boundaries, merged ->
      boundaries
      |> Encoding.stringify_keys()
      |> Enum.reduce(merged, fn
        {field, %{} = key_boundaries}, merged ->
          Enum.reduce(key_boundaries, merged, fn {key, values}, merged ->
            put_boundary(merged, field, key, List.wrap(values))
          end)

        _entry, merged ->
          merged
      end)
    end)
  end

  # --- per-event resolution ----------------------------------------------------

  @doc "Field/key boundary context of a provenance map: a default boundary and per-field key boundaries."
  def provenance_context(%{} = provenance) do
    default =
      case provenance_boundaries(provenance) do
        [trust_boundary] -> trust_boundary
        _boundaries -> nil
      end

    %{"default" => default, "field_keys" => provenance_field_keys(provenance)}
  end

  def provenance_context(_provenance), do: %{}

  @doc "Resolves the boundary of one event from a provenance context (or a plain boundary string)."
  def event_boundary(%{"field_keys" => field_keys, "default" => default}, field, key) do
    case get_in(field_keys, [field, Encoding.encode_value(key) || "default"]) do
      trust_boundary when is_binary(trust_boundary) and trust_boundary != "" -> trust_boundary
      _trust_boundary -> default
    end
  end

  def event_boundary(trust_boundary, _field, _key)
      when is_binary(trust_boundary) and trust_boundary != "",
      do: trust_boundary

  def event_boundary(_trust_boundary, _field, _key), do: nil

  defp provenance_field_keys(provenance) do
    effective_sources = Map.get(provenance, "effective_sources", %{})

    provenance
    |> Map.get("sources", [])
    |> Enum.reduce(%{}, fn source, field_keys ->
      source = Encoding.stringify_keys(source)

      source
      |> feedback_boundary_maps()
      |> Enum.reduce(
        field_keys,
        &merge_effective(&2, &1, Map.get(source, "source"), effective_sources)
      )
    end)
  end

  defp feedback_boundary_maps(source) do
    replay =
      Encoding.stringify_keys(Map.get(source, "source_operational_feedback_provenance", %{}))

    [source, replay | Enum.map(Map.get(replay, "sources", []), &Encoding.stringify_keys/1)]
    |> Enum.flat_map(fn
      %{"feedback_trust_boundaries" => %{} = boundaries} -> [boundaries]
      _holder -> []
    end)
  end

  defp merge_effective(field_keys, boundaries, source_name, effective_sources) do
    boundaries
    |> Encoding.stringify_keys()
    |> Enum.reduce(field_keys, fn {field, key_boundaries}, field_keys ->
      with true <- effective_source?(field, source_name, effective_sources),
           true <- is_map(key_boundaries),
           resolved when resolved != %{} <- unique_per_key(key_boundaries) do
        Map.update(field_keys, field, resolved, &Map.merge(&1, resolved))
      else
        _skip -> field_keys
      end
    end)
  end

  defp unique_per_key(key_boundaries) do
    key_boundaries
    |> Encoding.stringify_keys()
    |> Enum.reduce(%{}, fn {key, values}, resolved ->
      case values
           |> List.wrap()
           |> Enum.map(&Encoding.encode_value/1)
           |> Enum.reject(&(&1 in [nil, ""]))
           |> Enum.uniq() do
        [trust_boundary] -> Map.put(resolved, key, trust_boundary)
        _values -> resolved
      end
    end)
  end

  defp effective_source?(_field, _source_name, effective_sources)
       when not is_map(effective_sources), do: true

  defp effective_source?(field, source_name, effective_sources) do
    case Map.get(effective_sources, field) do
      nil -> true
      ^source_name -> true
      _other -> false
    end
  end
end
