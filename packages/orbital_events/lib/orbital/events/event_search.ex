defmodule Orbital.Events.EventSearch do
  @moduledoc """
  Opt-in bounded scalar event search. Keeps discovery evidence distinct from
  root-bracket precision. Functions may supply their time derivative to search
  one observed stationary point inside each check interval. This cannot certify
  the absence of unresolved oscillations or multiple unobserved extrema.
  """
  alias Orbital.{Foundation.Epoch, Events.EventSearch.Source, Events.EventSearch.Function}
  alias Orbital.Foundation.Arguments
  alias Orbital.Events.EventSearch.Context

  @doc """
  Searches the original cadence grid. Optional `:candidate_intervals` restricts
  evaluation to whole grid cells touching the supplied sorted, disjoint closed
  spans. Optional `:sample_check` takes `{prerequisite_id, verify}`. The callback
  receives the function, prerequisite metadata and scalar value and returns `:ok`.
  Each searched sample of the other functions is charged and checked once.
  Recorded function observations describe underlying callbacks, while scan samples
  and window audits include prerequisite unknowns. The caller owns the proof
  that omitted cells are irrelevant. Results and unknowns describe the searched
  cells; gaps never form root brackets.

  With `:certified_interiors`, the caller certifies that every searched
  function and prerequisite stays known and strictly inside its passing
  region, outside its zero tolerance, throughout each supplied span.
  Consecutive grid cells inside a span can share one endpoint pair and one
  midpoint check. Uncertain edge cells retain the original grid and solver.
  """
  def run(%Source{} = source, functions, opts) do
    previous_context = Context.current()

    try do
      %{
        functions: functions,
        controls: controls,
        runs: runs,
        start: start,
        stop: stop,
        check: sample_check,
        record_ids: record_ids,
        full_grid?: full_grid?,
        certified_gap: certified_gap
      } =
        prepare!(source, functions, opts)

      Context.open(controls.max_evaluations)

      runtime = %{
        source: source,
        controls: controls,
        states: %{},
        values: %{},
        source_queries: 0,
        function_evaluations: 0
      }

      {rows, _runtime} =
        Enum.map_reduce(functions, runtime, fn f, runtime ->
          check =
            case sample_check do
              {%{id: id}, _} when id != f.id -> sample_check
              _ -> nil
            end

          {report, runtime} = search_runs(f, runs, Map.put(runtime, :sample_check, check))
          # The outer check is private to this search. Its runtime samples are
          # complete, while nested calls to the underlying function can differ.
          checked = if check, do: Map.values(runtime.values)
          {{report, f, checked}, %{runtime | values: %{}}}
        end)

      missing =
        if sample_check, do: Context.missing_observations(source)

      reports =
        Enum.map(rows, fn {report, f, checked} ->
          observations =
            if checked,
              do: checked ++ missing,
              else: Context.observations(f, source)

          audit(report, f, observations)
        end)

      counts = Context.counts()

      report = report(source, start, stop, runs, controls, counts, reports)

      report =
        if certified_gap > 0,
          do: Map.put(report, "certified_grid_gap_s", certified_gap),
          else: report

      report =
        if full_grid? do
          report
        else
          Map.put(
            report,
            "searched_scan_intervals",
            Enum.map(runs, fn run ->
              %{"starts_at_s" => hd(run), "ends_at_s" => List.last(run)}
            end)
          )
        end

      report =
        if record_ids == [],
          do: report,
          else:
            Map.merge(report, %{
              "recorded_function_ids" => record_ids,
              "function_observations" => Context.function_observations(record_ids)
            })

      {:ok, report}
    rescue
      e in [ArgumentError, KeyError, ArithmeticError] ->
        {:error, {:invalid_event_search, Exception.message(e)}}
    catch
      {:event_search_failed, reason} -> {:error, reason}
    after
      Context.restore(previous_context)
    end
  end

  @doc """
  Validates the same grid as `run/3` and specializes functions for its searched span.
  Returns `{:ok, functions, window}`. The window is nil when no cells overlap
  source coverage. Reuse the returned functions only within that search.
  """
  def prepare(%Source{} = source, functions, opts) do
    plan = prepare!(source, functions, opts)
    {:ok, plan.functions, plan.window}
  rescue
    e in [ArgumentError, KeyError, ArithmeticError] ->
      {:error, {:invalid_event_search, Exception.message(e)}}
  catch
    {:event_search_failed, reason} -> {:error, reason}
  end

  defp prepare!(source, functions, opts) do
    unless Keyword.keyword?(opts),
      do: raise(ArgumentError, "event search controls must be unique keywords")

    {record_ids, opts} = Keyword.pop(opts, :record_function_observations, [])

    unless is_list(record_ids) and length(record_ids) <= 32 and
             Enum.all?(record_ids, &is_binary/1) and
             length(record_ids) == length(Enum.uniq(record_ids)),
           do: raise(ArgumentError, "bounded unique observation function IDs required")

    {interiors, opts} = Keyword.pop(opts, :certified_interiors, [])
    {intervals, opts} = Keyword.pop(opts, :candidate_intervals)
    {check, opts} = Keyword.pop(opts, :sample_check)
    {start, stop, controls} = controls!(source, functions, opts)

    unless Enum.all?(record_ids, fn id -> Enum.any?(functions, &(&1.id == id)) end),
      do: raise(ArgumentError, "observation IDs must name searched functions")

    count = ceil((stop - start) / controls.max_check_step_s)
    {runs, full_grid?} = scan_grid(start, stop, controls.max_check_step_s, count, intervals)

    if discontinuous?(source, runs),
      do: throw({:event_search_failed, :discontinuous_state_source})

    {runs, certified_gap} = compact_runs(runs, interiors)

    window = preparation_window(source, runs)

    functions =
      Enum.map(functions, fn f ->
        case Function.prepare(f, window) do
          {:ok, prepared} ->
            prepared

          {:error, reason} ->
            throw({:event_search_failed, {:event_function_preparation_failed, f.id, reason}})
        end
      end)

    %{
      functions: functions,
      window: window,
      controls: controls,
      start: start,
      stop: stop,
      runs: runs,
      full_grid?: full_grid?,
      certified_gap: certified_gap,
      check: sample_check!(check, functions),
      record_ids: record_ids
    }
  end

  defp preparation_window(source, runs) do
    first = Epoch.to_seconds(source.start)
    last = Epoch.to_seconds(source.stop)
    # Disjoint candidate runs can straddle the source without ever touching it.
    case Enum.filter(runs, fn run -> hd(run) <= last and List.last(run) >= first end) do
      [] ->
        nil

      [run | _] = active ->
        Source.window(
          source,
          hd(run),
          List.last(List.last(active)),
          Enum.sum_by(active, &length/1)
        )
    end
  end

  # A velocity jump can change a detector sign without passing through zero.
  # Reject affected intervals, including a jump at the right endpoint.
  defp discontinuous?(source, runs) do
    Enum.any?(Map.get(source.provenance, "discontinuities_s", []), fn t ->
      Enum.any?(runs, fn run -> hd(run) < t and t <= List.last(run) end)
    end)
  end

  defp report(source, start, stop, runs, controls, counts, reports) do
    %{
      "format" => "event_search.v1",
      "source" => Source.describe(source),
      "starts_at_s" => start,
      "ends_at_s" => stop,
      "scan_epoch_count" => Enum.sum(Enum.map(runs, &length/1)),
      "maximum_observed_scan_gap_s" => Enum.reduce(runs, 0, &max_gap/2),
      "controls" => Map.from_struct(controls) |> Map.new(fn {k, v} -> {Atom.to_string(k), v} end),
      "status" =>
        if(Enum.any?(reports, &(&1["status"] == "unknown")),
          do: "unknown",
          else: "complete_under_search_policy"
        ),
      "source_query_count" => counts.source_queries,
      "function_evaluation_count" => counts.function_evaluations,
      "results" => reports,
      "limits" => [
        "finite scan and optional observed derivative sign changes; no proof that all crossings or grazes were discovered",
        "root brackets bound time relative to the supplied state/function model, not physical uncertainty",
        "state sources and event functions must remain deterministic under captured assumptions",
        "a zero-event result is not proof of continuous event absence"
      ]
    }
  end

  defp max_gap([a, b | rest], gap), do: max_gap([b | rest], max(gap, b - a))
  defp max_gap(_, gap), do: gap

  defp result(f, events, windows, issues) do
    %{
      "function" => Function.describe(f),
      "status" => if(issues == [], do: "complete_under_search_policy", else: "unknown"),
      "events" => events,
      "condition_windows" => windows,
      "window_boundary_policy" => "estimates_with_bracket_uncertainty_not_eligible_side_bounds",
      "uncovered_intervals" => merge_issues(issues),
      "discovery_policy" => "sampled_sign_changes_and_observed_derivative_extrema",
      "root_timing_scope" => "supplied_state_and_function_model"
    }
  end

  @doc false
  # Only complete, continuous, built-in elevation reports enter here.
  # Keep the report schema and control validation shared with ground_search.
  def access_report(source, f, opts, mask, {n, intervals, roots, elevations}) do
    {start, stop, controls} = controls!(source, [f], opts)

    if Context.current(),
      do: raise(ArgumentError, "nested event searches are unsupported inside event callbacks")

    step = controls.max_check_step_s
    times = scan_epochs(start, stop, step, ceil((stop - start) / step))

    events =
      for {t, l, r, e, d, exact} <- roots do
        sample = %{t: t, value: e - mask, metadata: %{"elevation_deg" => e}}
        direction = elem({:increasing, :decreasing, :touching, :boundary}, d)

        event(
          f,
          %{t: l},
          %{t: r},
          sample,
          direction,
          if(exact, do: "exact_sample_zero", else: "sign_change_root")
        )
      end

    windows =
      for {a, b} <- intervals do
        left = boundary(a, events)
        right = boundary(b, events)

        kind = fn edge ->
          if edge["kind"] == "estimated_event", do: "refined_event", else: "scan_or_search_clip"
        end

        %{
          "starts_at_s" => a,
          "ends_at_s" => b,
          "evidence" => "condition_at_tested_epochs",
          "start_kind" => kind.(left),
          "end_kind" => kind.(right),
          "start_boundary" => left,
          "end_boundary" => right
        }
      end

    values = for <<e::float-native <- elevations>>, do: e

    samples =
      Enum.zip_with(times, values, fn t, e ->
        %{
          "epoch_s" => t,
          "value" => e - mask,
          "rate" => :null,
          "metadata" => %{"elevation_deg" => e}
        }
      end)

    item = Map.put(result(f, events, windows, []), "scan_samples", samples)

    {:ok,
     report(
       source,
       start,
       stop,
       [times],
       controls,
       %{source_queries: n, function_evaluations: n},
       [item]
     )}
  rescue
    e in [ArgumentError, KeyError, ArithmeticError] ->
      {:error, {:invalid_event_search, Exception.message(e)}}
  end

  @doc false
  # A built-in elevation function on a continuous source never queries another
  # state or function. Its scalar observations are the complete audit trail.
  # Only root refinement can revisit a sample. Keep the audit trail in a list
  # and reserve the lookup map for intervals with crossings.
  def ground_search(source, f, opts) do
    {start, stop, controls} = controls!(source, [f], opts)
    count = ceil((stop - start) / controls.max_check_step_s)
    {runs, true} = scan_grid(start, stop, controls.max_check_step_s, count, nil)

    if Context.current(),
      do: raise(ArgumentError, "nested event searches are unsupported inside event callbacks")

    runtime = %{
      source: source,
      controls: controls,
      values: %{},
      sample_check: nil,
      ground: [],
      evaluations: 0
    }

    {result, runtime} = search_runs(f, runs, runtime)
    result = audit(result, f, runtime.ground)
    n = runtime.evaluations
    counts = %{source_queries: n, function_evaluations: n}
    {:ok, report(source, start, stop, runs, controls, counts, [result])}
  rescue
    e in [ArgumentError, KeyError, ArithmeticError] ->
      {:error, {:invalid_event_search, Exception.message(e)}}
  catch
    {:event_search_failed, reason} -> {:error, reason}
  end

  @doc false
  # Trusted point-search accelerators return only sign-change brackets and
  # logical counts. Re-evaluate each root on the supplied source for metadata
  # and reject the entire batch if even one midpoint value disagrees.
  def point_search(source, functions, opts, scan) do
    {start, stop, controls} = controls!(source, functions, opts)
    step = controls.max_check_step_s
    count = ceil((stop - start) / step)

    with true <- count in 1..10_000 and not controls.include_samples and is_nil(Context.current()),
         true <-
           Enum.all?(
             functions,
             &match?(%Function{condition: :none, direction: :any, root_filter: nil}, &1)
           ),
         false <- discontinuous?(source, [[start, stop]]),
         times = scan_epochs(start, stop, step, count),
         tolerance = Enum.max_by(functions, & &1.value_tolerance).value_tolerance,
         {queries, evaluations, groups}
         when length(groups) == length(functions) and
                queries + evaluations <= controls.max_evaluations <- scan.(times, tolerance) do
      reports =
        Enum.zip_with(functions, groups, fn f, roots ->
          events =
            for {a, b, mid, increasing, value} <- roots do
              with {:ok, state} <- Source.at(source, mid),
                   {:ok, ^value, nil, metadata} <- Function.call(f, state) do
                sample = %{t: mid, value: value, metadata: metadata}
                direction = if increasing, do: :increasing, else: :decreasing
                event(f, %{t: a}, %{t: b}, sample, direction, "sign_change_root")
              else
                _ -> throw(:inconsistent_point_search)
              end
            end

          result(f, events, [], [])
        end)

      counts = %{source_queries: queries, function_evaluations: evaluations}
      {:ok, report(source, start, stop, [times], controls, counts, reports)}
    else
      _ -> :fallback
    end
  rescue
    _ in [ArgumentError, ArithmeticError, KeyError] -> :fallback
  catch
    :inconsistent_point_search -> :fallback
  end

  # Keep both grid points adjacent to each certificate boundary. A long cell
  # only replaces consecutive fine cells wholly inside the same certificate.
  defp compact_runs(runs, []), do: {runs, 0}

  defp compact_runs(runs, spans) do
    validate_spans!(spans)
    Enum.map_reduce(runs, 0, fn times, total -> compact(times, spans, [], total) end)
  end

  defp compact([], _, rev, total), do: {Enum.reverse(rev), total}
  defp compact(times, [], rev, total), do: {Enum.reverse(rev, times), total}

  defp compact(times, [{a, b} | rest], rev, total) do
    {before, times} = Enum.split_while(times, &(&1 < a))
    {inside, times} = Enum.split_while(times, &(&1 <= b))
    rev = Enum.reverse(before, rev)

    case inside do
      [first, _, _ | _] ->
        last = List.last(inside)
        compact(times, rest, [last, first | rev], total + (last - first))

      _ ->
        compact(times, rest, Enum.reverse(inside, rev), total)
    end
  end

  @doc false
  def scan_epochs(start, stop, step, count) when count in 1..10_000 do
    times = [start | for(i <- 1..count, do: min(stop, start + i * step))]

    unless length(Enum.dedup_by(times, &(&1 * 1.0))) == count + 1 and List.last(times) == stop,
      do: raise(ArgumentError, "event scan epochs cannot resolve the requested cadence")

    times
  end

  defp scan_grid(start, stop, step, count, intervals) when count <= 10_000 do
    times = scan_epochs(start, stop, step, count)
    runs = scan_runs(times, intervals)
    {runs, runs == [times]}
  end

  # Locate touching cells on the actual floating-point grid. The two binary
  # searches deliberately include both cells when a span touches a grid epoch.
  defp scan_grid(start, stop, step, count, spans) when is_list(spans) do
    validate_spans!(spans)
    epoch = fn i -> if i == 0, do: start, else: min(stop, start + i * step) end

    ranges =
      Enum.reduce(spans, [], fn {a, b}, ranges ->
        if b < start or a > stop do
          ranges
        else
          lo = max(0, first_index(0, count + 1, &(epoch.(&1) >= a)) - 1)
          hi = min(count, first_index(0, count + 1, &(epoch.(&1) > b)))

          case ranges do
            [{prev, last} | tail] when lo <= last -> [{prev, max(last, hi)} | tail]
            _ -> [{lo, hi} | ranges]
          end
        end
      end)

    cells = Enum.reduce(ranges, 0, fn {lo, hi}, n -> n + hi - lo end)
    if cells > 10_000, do: raise(ArgumentError, "event scan exceeds 10000 intervals")

    runs =
      for {lo, hi} <- Enum.reverse(ranges) do
        times = Enum.map(lo..hi, epoch)

        unless hi > lo and length(Enum.dedup_by(times, &(&1 * 1.0))) == hi - lo + 1,
          do: raise(ArgumentError, "event scan epochs cannot resolve the requested cadence")

        times
      end

    {runs, false}
  end

  defp scan_grid(_, _, _, _, _), do: raise(ArgumentError, "event scan exceeds 10000 intervals")

  defp first_index(lo, hi, _) when lo == hi, do: lo

  defp first_index(lo, hi, predicate) do
    mid = div(lo + hi, 2)

    if predicate.(mid),
      do: first_index(lo, mid, predicate),
      else: first_index(mid + 1, hi, predicate)
  end

  # Keep entire original grid cells touching a candidate span. Each connected
  # run gets independent brackets; all runs share the source, caches and budget.
  defp scan_runs(times, nil), do: [times]

  defp scan_runs(times, spans) when is_list(spans) do
    validate_spans!(spans)

    {groups, _} =
      times
      |> Enum.chunk_every(2, 1, :discard)
      |> Enum.map_reduce(spans, fn [a, b], spans ->
        remaining = Enum.drop_while(spans, fn {_, last} -> last < a end)
        keep = match?([{first, _} | _] when first <= b, remaining)
        {{keep, a, b}, remaining}
      end)

    for [{true, a, _} | _] = group <- Enum.chunk_by(groups, &elem(&1, 0)),
        do: [a | Enum.map(group, &elem(&1, 2))]
  end

  defp scan_runs(_, _), do: raise(ArgumentError, "expected a list of candidate intervals")

  defp validate_spans!(spans) do
    Enum.reduce(spans, nil, fn
      {a, b}, previous
      when is_number(a) and is_number(b) and a <= b and
             (is_nil(previous) or previous < a) ->
        b

      _, _ ->
        raise ArgumentError, "candidate intervals must be ordered and disjoint"
    end)
  end

  defp search_runs(f, [], runtime), do: search(f, [], runtime)
  defp search_runs(f, [times], runtime), do: search(f, times, runtime)

  defp search_runs(f, runs, runtime) do
    {[first | _] = reports, runtime} = Enum.map_reduce(runs, runtime, &search(f, &1, &2))
    fields = ~w(events condition_windows uncovered_intervals)
    fields = if runtime.controls.include_samples, do: ["scan_samples" | fields], else: fields

    merged =
      Enum.reduce(fields, first, fn key, acc ->
        Map.put(acc, key, Enum.flat_map(reports, &Map.fetch!(&1, key)))
      end)

    status =
      if Enum.any?(reports, &(&1["status"] == "unknown")), do: "unknown", else: first["status"]

    {Map.put(merged, "status", status), runtime}
  end

  defmodule Controls do
    @moduledoc false
    defstruct [
      :max_check_step_s,
      :time_tolerance_s,
      :max_iterations,
      :max_evaluations,
      :include_samples
    ]
  end

  defp sample_check!(nil, _functions), do: nil

  defp sample_check!({id, verify}, functions) when is_function(verify, 3) do
    prerequisite =
      Enum.find(functions, &(&1.id == id)) ||
        raise ArgumentError, "unknown sample check prerequisite"

    {prerequisite, verify}
  end

  defp sample_check!(_, _), do: raise(ArgumentError, "invalid sample check")

  defp controls!(source, functions, opts) do
    unless is_list(functions) and length(functions) in 1..32 and
             Enum.all?(functions, &match?(%Function{}, &1)),
           do: raise(ArgumentError, "1..32 event functions required")

    if length(Enum.uniq_by(functions, & &1.id)) != length(functions),
      do: raise(ArgumentError, "duplicate event function IDs")

    Enum.each(functions, fn f ->
      Function.new!(f.id, f.evaluate,
        units: f.units,
        value_tolerance: f.value_tolerance,
        condition: f.condition,
        direction: f.direction,
        labels: f.labels,
        root_filter: f.root_filter,
        assumptions: f.assumptions
      )
    end)

    keys = ~w(starts_at ends_at max_check_step_s time_tolerance_s max_iterations max_evaluations)a

    unless Keyword.keyword?(opts) and
             Enum.sort(Keyword.keys(opts) -- [:include_samples]) == Enum.sort(keys) and
             length(opts) == length(Enum.uniq(Keyword.keys(opts))),
           do:
             raise(ArgumentError, "explicit event search window and numerical controls required")

    a = opts[:starts_at]
    b = opts[:ends_at]

    unless match?(%Epoch{}, a) and match?(%Epoch{}, b),
      do: raise(ArgumentError, "explicit Epoch search bounds required")

    start =
      Arguments.number!(
        Orbital.Foundation.Epoch.to_seconds(a),
        "event search start",
        -1.0e12,
        1.0e12
      )

    stop =
      Arguments.number!(
        Orbital.Foundation.Epoch.to_seconds(b),
        "event search end",
        -1.0e12,
        1.0e12
      )

    unless a.scale == source.start.scale and b.scale == a.scale and stop > start,
      do:
        raise(
          ArgumentError,
          "event window must be ordered and match the explicit source time scale"
        )

    step = Arguments.positive!(opts[:max_check_step_s], "event maximum check step")
    tolerance = Arguments.positive!(opts[:time_tolerance_s], "event time tolerance")

    unless tolerance < step,
      do: raise(ArgumentError, "event time tolerance must be smaller than scan cadence")

    include = Keyword.get(opts, :include_samples, false)
    unless is_boolean(include), do: raise(ArgumentError, "include_samples must be boolean")

    {start, stop,
     %Controls{
       max_check_step_s: step,
       time_tolerance_s: tolerance,
       max_iterations: integer!(opts[:max_iterations], 128),
       max_evaluations: integer!(opts[:max_evaluations], 100_000),
       include_samples: include
     }}
  end

  defp integer!(n, upper) do
    unless is_integer(n) and n in 1..upper,
      do: raise(ArgumentError, "event budget must be 1..#{upper}")

    n
  end

  # A guarded scalar can only run after its prerequisite succeeds at that epoch.
  defp grid_samples(f, times, %{ground: _} = runtime),
    do: Enum.map_reduce(times, runtime, fn t, r -> ground_sample(f, t, r) end)

  defp grid_samples(f, times, runtime)
       when is_nil(f.scan_batch) or not is_nil(runtime.sample_check),
       do: Enum.map_reduce(times, runtime, fn t, r -> sample(f, t, r) end)

  defp grid_samples(f, times, runtime) do
    {chunks, runtime} =
      Enum.map_reduce(Enum.chunk_every(times, 32), runtime, fn chunk, r ->
        context = Context.current()
        # A complete-model sample can read its state and one lookback plus the function call.
        # Near exhaustion keep scalar ordering, including which error occurs first.
        if context.max - context.source_queries - context.function_evaluations >=
             3 * length(chunk) do
          {states, r} = Enum.map_reduce(chunk, r, &state/2)
          known = for {:ok, state} <- states, do: state

          case f.scan_batch.(known) do
            {:ok, results} when length(results) == length(known) ->
              prepared = Map.new(Enum.zip(known, results))

              Enum.map_reduce(Enum.zip(chunk, states), r, fn
                {t, {:ok, state}}, r -> sample(f, t, r, fn -> Map.fetch!(prepared, state) end)
                {t, _}, r -> sample(f, t, r)
              end)

            :scalar ->
              Enum.map_reduce(chunk, r, fn t, r -> sample(f, t, r) end)

            _ ->
              raise ArgumentError, "invalid batch event results"
          end
        else
          Enum.map_reduce(chunk, r, fn t, r -> sample(f, t, r) end)
        end
      end)

    {Enum.concat(chunks), runtime}
  end

  defp search(f, times, runtime) do
    {samples, runtime} = grid_samples(f, times, runtime)

    {events, issues, windows, runtime} =
      Enum.reduce(Enum.chunk_every(samples, 2, 1, :discard), {[], [], [], runtime}, fn [a, b],
                                                                                       {events,
                                                                                        issues,
                                                                                        windows,
                                                                                        r} ->
        {found, gaps, r} = interval(f, a, b, r)
        {parts, gaps2, r} = windows(f, a, b, found, gaps, r)

        {Enum.reverse(found, events), Enum.reverse(gaps2, Enum.reverse(gaps, issues)),
         Enum.reverse(parts, windows), r}
      end)

    hits = exact_hits(f, samples, nil, [])
    all_events = Enum.reverse(events, hits)

    events =
      all_events
      |> Enum.filter(&accept?(f, &1))
      |> Enum.uniq_by(&{&1["bracket_start_s"] * 1.0, &1["bracket_end_s"] * 1.0, &1["direction"]})
      |> Enum.sort_by(& &1["epoch_s"])

    direction_issues =
      for e <- hits,
          e["direction"] == "boundary" and f.direction != :any,
          do: issue(e["epoch_s"], e["epoch_s"], "boundary_direction_unknown")

    issues = Enum.reverse(issues, direction_issues)

    windows =
      merge_windows(Enum.reverse(windows))
      |> Enum.map(fn w ->
        start_edge = boundary(w["starts_at_s"], all_events)
        end_edge = boundary(w["ends_at_s"], all_events)

        Map.merge(w, %{
          "starts_at_s" => Map.get(start_edge, "estimate_s", w["starts_at_s"]),
          "ends_at_s" => Map.get(end_edge, "estimate_s", w["ends_at_s"]),
          "start_boundary" => start_edge,
          "end_boundary" => end_edge,
          "start_kind" =>
            if(start_edge["kind"] == "estimated_event",
              do: "refined_event",
              else: w["start_kind"]
            ),
          "end_kind" =>
            if(end_edge["kind"] == "estimated_event", do: "refined_event", else: w["end_kind"])
        })
      end)
      |> Enum.filter(&(&1["ends_at_s"] > &1["starts_at_s"]))

    report = result(f, events, windows, issues)

    report =
      if runtime.controls.include_samples,
        do: Map.put(report, "scan_samples", Enum.map(samples, &json_sample/1)),
        else: report

    {report, runtime}
  end

  # Keep the neighbours local to this scan run. Most samples are nonzero
  # and need neither a plateau check nor a direction estimate.
  defp exact_hits(_, [], _, hits), do: Enum.reverse(hits)

  defp exact_hits(f, [%{status: :known, value: value} = s | rest], previous, hits)
       when value == 0 do
    following = List.first(rest)

    hits =
      if Enum.any?([previous, following], fn n -> n != nil and known?(n) and near?(f, n) end) do
        hits
      else
        direction =
          cond do
            is_number(s.rate) and s.rate != 0 ->
              if(s.rate > 0, do: :increasing, else: :decreasing)

            previous != nil and following != nil and known?(previous) and known?(following) ->
              direction(previous.value, following.value)

            true ->
              :boundary
          end

        [event(f, s, s, s, direction, "exact_sample_zero") | hits]
      end

    exact_hits(f, rest, s, hits)
  end

  defp exact_hits(f, [s | rest], _, hits), do: exact_hits(f, rest, s, hits)

  defp interval(f, a, b, runtime) do
    cond do
      not known?(a) or not known?(b) ->
        {[], [issue(a.t, b.t, "unknown_scan_endpoint")], runtime}

      near?(f, a) and near?(f, b) ->
        {[], [issue(a.t, b.t, "nonisolated_or_underresolved_zero")], runtime}

      true ->
        if is_number(a.rate) and is_number(b.rate) and opposite?(a.rate, b.rate) do
          case refine(f, a, b, :rate, runtime, 0) do
            {:ok, left, right, critical, runtime} ->
              {roots1, gaps1, runtime} = crossing(f, a, critical, runtime)
              {roots2, gaps2, runtime} = crossing(f, critical, b, runtime)

              contact =
                if roots1 == [] and roots2 == [] and near?(f, critical),
                  do: [
                    event(
                      f,
                      left,
                      right,
                      critical,
                      :touching,
                      "stationary_contact_within_value_tolerance"
                    )
                  ],
                  else: []

              {roots1 ++ roots2 ++ contact, gaps1 ++ gaps2, runtime}

            {:unknown, reason, runtime} ->
              {[], [issue(a.t, b.t, reason)], runtime}
          end
        else
          crossing(f, a, b, runtime)
        end
    end
  end

  defp crossing(f, a, b, runtime) do
    if opposite?(a.value, b.value) do
      case refine(f, a, b, :value, runtime, 0) do
        {:ok, left, right, root, runtime} ->
          {[event(f, left, right, root, direction(a.value, b.value), "sign_change_root")], [],
           runtime}

        {:unknown, reason, runtime} ->
          {[], [issue(a.t, b.t, reason)], runtime}
      end
    else
      {[], [], runtime}
    end
  end

  defp refine(f, a, b, component, runtime, iteration) do
    mid = a.t + (b.t - a.t) / 2

    cond do
      iteration >= runtime.controls.max_iterations ->
        {:unknown, "root_iteration_limit", runtime}

      mid <= a.t or mid >= b.t ->
        {:unknown, "root_epoch_resolution_insufficient", runtime}

      true ->
        {s, runtime} = sample(f, mid, runtime)

        cond do
          not known?(s) or not is_number(Map.get(s, component)) ->
            {:unknown, "root_function_unknown", runtime}

          Map.fetch!(s, component) == 0 ->
            {:ok, s, s, s, runtime}

          b.t - a.t <= runtime.controls.time_tolerance_s ->
            {:ok, a, b, s, runtime}

          opposite?(Map.fetch!(a, component), Map.fetch!(s, component)) ->
            refine(f, a, s, component, runtime, iteration + 1)

          true ->
            refine(f, s, b, component, runtime, iteration + 1)
        end
    end
  end

  defp event(f, a, b, s, direction, kind) do
    %{
      "function_id" => f.id,
      "type" => Map.get(f.labels, direction, f.id),
      "epoch_s" => s.t,
      "direction" => Atom.to_string(direction),
      "event_class" => kind,
      "timing_target" =>
        if(kind == "stationary_contact_within_value_tolerance",
          do: "stationary_point_not_proven_function_zero",
          else:
            if(f.assumptions["boundary"] == "threshold_transition",
              do: "threshold_transition",
              else: "event_function_zero"
            )
        ),
      "solver" =>
        if(kind == "exact_sample_zero", do: "sampled_exact_zero", else: "bracketed_bisection"),
      "bracket_start_s" => a.t,
      "bracket_end_s" => b.t,
      "bracket_width_s" => b.t - a.t,
      "midpoint_time_bound_s" => (b.t - a.t) / 2,
      "value" => s.value,
      "value_units" => f.units,
      "metadata" => s.metadata
    }
  end

  defp accept?(f, e) do
    direction = f.direction == :any or Atom.to_string(f.direction) == e["direction"]
    filter = if f.root_filter, do: f.root_filter.(e["metadata"]), else: true
    unless is_boolean(filter), do: raise(ArgumentError, "event root filter must return boolean")
    direction and filter
  end

  defp windows(%{condition: :none}, _, _, _, _, r), do: {[], [], r}

  defp windows(f, a, b, events, gaps, r) do
    if gaps != [] or not known?(a) or not known?(b) do
      {[], [], r}
    else
      if events == [] do
        classify_window(f, a, b, events, a.t, b.t, {[], [], r})
      else
        times =
          [a.t, b.t | Enum.map(events, & &1["epoch_s"])]
          |> Enum.sort()
          |> Enum.dedup_by(&(&1 * 1.0))

        Enum.reduce(Enum.chunk_every(times, 2, 1, :discard), {[], [], r}, fn [start, stop], acc ->
          classify_window(f, a, b, events, start, stop, acc)
        end)
      end
    end
  end

  defp classify_window(f, a, b, events, start, stop, {windows, issues, r}) do
    mid = start + (stop - start) / 2

    if mid <= start or mid >= stop do
      {windows, issues ++ [issue(start, stop, "window_epoch_resolution_insufficient")], r}
    else
      {s, r} =
        if events == [] and is_map_key(r, :ground),
          do: ground_sample(f, mid, r),
          else: sample(f, mid, r)

      cond do
        not known?(s) ->
          {windows, issues ++ [issue(start, stop, "window_function_unknown")], r}

        ((start == a.t and opposite?(a.value, s.value)) or
           (stop == b.t and opposite?(s.value, b.value))) and
            not Enum.any?(events, fn e ->
              e["bracket_start_s"] <= start and e["bracket_end_s"] >= stop
            end) ->
          evidence =
            Map.merge(
              issue(start, stop, "unresolved_crossings_observed_by_window_midpoint"),
              %{
                "midpoint_s" => mid,
                "midpoint_value" => s.value,
                "scan_start_value" => a.value,
                "scan_end_value" => b.value
              }
            )

          {windows, issues ++ [evidence], r}

        (f.condition == :nonnegative and s.value >= 0) or
            (f.condition == :nonpositive and s.value <= 0) ->
          w = %{
            "starts_at_s" => start,
            "ends_at_s" => stop,
            "evidence" => "condition_at_tested_epochs",
            "start_kind" => if(start == a.t, do: "scan_or_search_clip", else: "refined_event"),
            "end_kind" => if(stop == b.t, do: "scan_or_search_clip", else: "refined_event")
          }

          {windows ++ [w], issues, r}

        true ->
          {windows, issues, r}
      end
    end
  end

  defp audit(report, f, observations) do
    # Only unknown observations can invalidate a bracket. For a condition
    # window, a known sample on the allowed side cannot contradict any edge.
    {unknown, violations} =
      Enum.reduce(observations, {[], []}, fn
        %{status: :unknown, t: t}, {unknown, bad} ->
          {[t | unknown], bad}

        %{value: v, t: t}, {unknown, bad}
        when (f.condition == :nonnegative and v < 0) or
               (f.condition == :nonpositive and v > 0) ->
          {unknown, [t | bad]}

        _, acc ->
          acc
      end)

    {events, event_gaps} =
      Enum.reduce(report["events"], {[], []}, fn e, {events, gaps} ->
        if Enum.any?(unknown, &(&1 >= e["bracket_start_s"] and &1 <= e["bracket_end_s"])) do
          {events,
           [
             issue(
               e["bracket_start_s"],
               e["bracket_end_s"],
               "observed_unknown_inside_event_bracket"
             )
             | gaps
           ]}
        else
          {[e | events], gaps}
        end
      end)

    {windows, window_gaps} =
      Enum.reduce(report["condition_windows"], {[], []}, fn w, {windows, gaps} ->
        left = w["starts_at_s"]
        right = w["ends_at_s"]

        edges =
          Enum.filter(
            [w["start_boundary"], w["end_boundary"]],
            &(&1["kind"] == "estimated_event")
          )

        uncertain = fn t ->
          Enum.any?(edges, &(t >= &1["bracket_start_s"] and t <= &1["bracket_end_s"]))
        end

        contradiction =
          Enum.any?(unknown, &((&1 >= left and &1 <= right) or uncertain.(&1))) or
            Enum.any?(violations, &(&1 >= left and &1 <= right and not uncertain.(&1)))

        if contradiction,
          do:
            {windows,
             [issue(w["starts_at_s"], w["ends_at_s"], "observed_condition_contradiction") | gaps]},
          else: {[w | windows], gaps}
      end)

    gaps = merge_issues(report["uncovered_intervals"] ++ event_gaps ++ window_gaps)

    %{
      report
      | "events" => Enum.reverse(events),
        "condition_windows" => Enum.reverse(windows),
        "uncovered_intervals" => gaps,
        "status" => if(gaps == [], do: "complete_under_search_policy", else: "unknown")
    }
  end

  defp boundary(t, events) do
    exact = Enum.find(events, &(&1["epoch_s"] == t))
    containing = Enum.filter(events, &(t >= &1["bracket_start_s"] and t <= &1["bracket_end_s"]))
    candidate = exact || Enum.min_by(containing, &abs(&1["epoch_s"] - t), fn -> nil end)

    case candidate do
      nil ->
        %{"kind" => "scan_or_search_clip"}

      e ->
        Map.merge(
          Map.take(e, ~w(bracket_start_s bracket_end_s midpoint_time_bound_s timing_target)),
          %{"kind" => "estimated_event", "estimate_s" => e["epoch_s"]}
        )
    end
  end

  defp merge_windows(windows) do
    Enum.reduce(windows, [], fn w, acc ->
      case acc do
        [last | rest] ->
          if(last["ends_at_s"] == w["starts_at_s"],
            do: [%{last | "ends_at_s" => w["ends_at_s"], "end_kind" => w["end_kind"]} | rest],
            else: [w | acc]
          )

        _ ->
          [w | acc]
      end
    end)
    |> Enum.reverse()
  end

  defp merge_issues(issues),
    do:
      Enum.uniq_by(issues, &{&1["starts_at_s"] * 1.0, &1["ends_at_s"] * 1.0, &1["reason"]})
      |> Enum.sort_by(& &1["starts_at_s"])

  defp issue(a, b, reason), do: %{"starts_at_s" => a, "ends_at_s" => b, "reason" => reason}
  defp opposite?(a, b), do: (a < 0 and b > 0) or (a > 0 and b < 0)

  defp direction(a, b) do
    cond do
      a < 0 and b > 0 -> :increasing
      a > 0 and b < 0 -> :decreasing
      true -> :touching
    end
  end

  defp known?(s), do: s.status == :known
  defp near?(f, s), do: abs(s.value) <= f.value_tolerance

  defp json_sample(s) do
    if known?(s),
      do: %{
        "epoch_s" => s.t,
        "value" => s.value,
        "rate" => s.rate || :null,
        "metadata" => s.metadata
      },
      else: %{"epoch_s" => s.t, "status" => "unknown", "reason" => inspect(s.reason)}
  end

  defp ground_sample(f, t, r) do
    if 2 * r.evaluations + 2 > r.controls.max_evaluations,
      do: throw({:event_search_failed, :event_search_evaluation_budget_exhausted})

    with {:ok, state} <- Source.at(r.source, t),
         {:ok, value, nil, metadata} <- f.evaluate.(state) do
      Arguments.number!(value, "event function value", -1.0e30, 1.0e30)
      s = %{t: t, status: :known, value: value, rate: nil, metadata: metadata}
      {s, %{r | ground: [s | r.ground], evaluations: r.evaluations + 1}}
    else
      {:unknown, reason} -> throw({:event_search_failed, reason})
      {:error, reason} -> throw({:event_search_failed, reason})
    end
  end

  defp sample(f, t, r, prepared \\ nil) do
    key = t * 1.0

    case Map.fetch(r.values, key) do
      {:ok, s} ->
        {s, r}

      :error when is_map_key(r, :ground) ->
        {s, r} = ground_sample(f, t, r)
        {s, %{r | values: Map.put(r.values, key, s)}}

      :error ->
        {state, r} = state(t, r)

        {s, r} =
          case state do
            {:unknown, reason} ->
              {%{t: t, status: :unknown, reason: reason}, r}

            {:ok, state} ->
              r = charge(r, :function_evaluations)

              s =
                case checked_call(
                       f,
                       state,
                       prepared || fn -> f.evaluate.(state) end,
                       r.sample_check
                     ) do
                  {:ok, value, rate, metadata} ->
                    # Function.call/2 validates scalar values and normalizes metadata
                    # before caching the callback result, including nested calls.
                    %{t: t, status: :known, value: value, rate: rate, metadata: metadata}

                  {:unknown, reason} ->
                    %{t: t, status: :unknown, reason: reason}

                  {:error, reason} ->
                    throw({:event_search_failed, reason})

                  _ ->
                    raise ArgumentError, "invalid event function result"
                end

              {s, r}
          end

        {s, %{r | values: Map.put(r.values, key, s)}}
    end
  end

  defp checked_call(f, state, callback, nil), do: Function.call_using(f, state, callback)

  defp checked_call(f, state, callback, {prerequisite, verify}) do
    Context.charge_sample_check!()

    with {:ok, _, _, evidence} <- Function.call(prerequisite, state),
         {:ok, value, rate, metadata} <-
           Function.call_using(f, state, fn ->
             case f.observation_projection do
               {id, evaluator, project}
               when id == prerequisite.id and evaluator === prerequisite.evaluate ->
                 project.(evidence)

               _ ->
                 callback.()
             end
           end) do
      unless verify.(f, evidence, value) == :ok,
        do: raise(ArgumentError, "sample check must return :ok")

      # Apply the same output budget as the former outer callback. Normalizing
      # caller-supplied atoms may have expanded the inner metadata.
      {:ok, value, rate, Context.normalize_metadata!(metadata)}
    end
  end

  defp state(t, r) do
    key = t * 1.0

    case Map.fetch(r.states, key) do
      {:ok, s} ->
        {s, r}

      :error ->
        r = charge(r, :source_queries)

        result =
          case Source.at(r.source, t) do
            {:error, reason} -> throw({:event_search_failed, reason})
            result -> result
          end

        {result, %{r | states: Map.put(r.states, key, result)}}
    end
  end

  defp charge(r, key) do
    case key do
      :source_queries -> %{r | source_queries: r.source_queries + 1}
      :function_evaluations -> %{r | function_evaluations: r.function_evaluations + 1}
    end
  end
end
