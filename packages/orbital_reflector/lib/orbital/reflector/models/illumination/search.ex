defmodule Orbital.Reflector.Models.Illumination.Search do
  @moduledoc false
  alias Orbital.Astro.Environment.{CachedEnvironment, PackedTimeline}
  alias Orbital.Astro.Propagators.Numerical.Gravity
  alias Orbital.Foundation.Frame
  alias Orbital.Reflector.Models.Illumination.Native.KernelV5

  def prepare(
        %{environment_provider: CachedEnvironment, time_scale: :utc, body: body} = scene,
        anchors,
        step
      ) do
    with {:ok, data} <- PackedTimeline.pack(scene.environment_config) do
      rows = pack(anchors, step)

      if byte_size(rows) >= 112 do
        KernelV5.prepare(
          data,
          rows,
          Gravity.zonal_j2(body.mu_km3_s2, body.equatorial_radius_km, body.j2)
        )
      end
    else
      _ -> nil
    end
  end

  def prepare(_, _, _), do: nil

  defp pack(rows, step) when is_binary(rows) do
    if byte_size(rows) <= 5_600_000 and valid_gaps?(rows, nil, step), do: rows, else: <<>>
  end

  defp pack(anchors, step) do
    # A rounded anchor gap longer than step may require two RK4 steps.
    # Never use the one-step kernel on such a table.
    inertial = Frame.earth_inertial_j2000()

    {rows, _} =
      Enum.reduce_while(anchors, {<<>>, nil}, fn
        %{
          epoch: %{seconds_since_j2000: t, scale: :utc},
          frame: frame,
          position_km: {x, y, z},
          velocity_km_s: {u, v, w}
        },
        {rows, previous} ->
          if Frame.compatible?(frame, inertial) and
               (is_nil(previous) or (t > previous and t - previous <= step)) and
               byte_size(rows) < 5_600_000 do
            {:cont,
             {<<rows::binary, t::float-native, x::float-native, y::float-native, z::float-native,
                u::float-native, v::float-native, w::float-native>>, t}}
          else
            {:halt, {<<>>, nil}}
          end

        _, _ ->
          {:halt, {<<>>, nil}}
      end)

    rows
  end

  defp valid_gaps?(<<>>, _, _), do: true

  defp valid_gaps?(<<t::float-native, _::binary-size(48), rest::binary>>, previous, step)
       when is_nil(previous) or (t > previous and t - previous <= step),
       do: valid_gaps?(rest, t, step)

  defp valid_gaps?(_, _, _), do: false

  alias Orbital.Reflector.Models.Illumination
  alias Illumination.Indexed
  alias Orbital.MissionAnalysis.Opportunity.Windows
  import Bitwise

  @reasons {nil, "timing_margin_below_epoch_resolution", "removed_by_mission_timing_margins",
            "insufficient_duration_after_bounds_and_margins", "candidate_endpoint_not_eligible",
            "observed_model_contradiction"}

  # A failed group invalidates the entire pair. The runner recomputes it
  # from scratch with the reference sampler and the original budget.
  @fallbacks {nil, :evaluation_budget, :epoch_resolution, :iteration_limit, :unsupported_source,
              :chunk_limit}
  def run(source, inputs, refinement, policy) do
    specs = Illumination.search_columns!()
    ids = List.to_tuple(Enum.map(specs, &elem(&1, 0)))

    controls =
      for x <- [
            policy.max_check_step_s,
            policy.time_tolerance_s,
            refinement.tracking_lookback_s,
            policy.entry_margin_s,
            policy.exit_margin_s,
            policy.max_iterations,
            policy.max_evaluations,
            if(refinement.time_blocks, do: 1, else: 0) | Enum.map(specs, &elem(&1, 2))
          ],
          into: <<>>,
          do: <<x::float>>

    {eligible, oversized} =
      Enum.split_with(inputs, fn {_, _, spans, inside} ->
        length(spans) <= 4096 and length(inside) <= 4096
      end)

    fallback = Map.new(oversized, fn {q, _, _, _} -> {q.id, {:fallback, :chunk_limit}} end)

    eligible
    |> Enum.chunk_every(8)
    |> Enum.reduce(fallback, fn chunk, acc ->
      work = for input <- chunk, into: <<>>, do: pack_request(input)
      results = KernelV5.search(source, controls, work)

      {rows, <<>>} =
        Enum.reduce(chunk, {acc, results}, fn {q, _, spans, _} = input,
                                              {rows,
                                               <<n::32, data::binary-size(n), rest::binary>>} ->
          data =
            if data == <<6>>, do: retry(source, controls, input, refinement, policy), else: data

          case data do
            <<0, groups::binary>> ->
              empty =
                if refinement.time_blocks and q.ends_at_s - q.starts_at_s > 1800 and spans != [],
                  do: 0.0,
                  else: 0

              decode = fn session -> decode(groups, session, policy, q.duration_s, ids, empty) end
              {Map.put(rows, q.id, decode), rest}

            <<code>> ->
              {Map.put(rows, q.id, {:fallback, elem(@fallbacks, code)}), rest}
          end
        end)

      rows
    end)
  end

  defp pack_request({q, session, spans, inside}) do
    row =
      <<q.starts_at_s::float, q.ends_at_s::float, q.duration_s::float,
        Indexed.pack_site(session)::binary, length(spans)::32, pack(spans)::binary,
        pack(inside)::binary>>

    <<byte_size(row)::32, row::binary>>
  end

  # Exhausting the shared dirty-call allowance is a scheduling decision.
  # Reissue each affected pair alone with its own budget. If it spans multiple
  # independent search blocks, preserve their original cadence origin and
  # restart each with the same per-block budget as Runner.search_blocks.
  defp retry(source, controls, {q, session, spans, inside}, refinement, policy) do
    groups =
      if refinement.time_blocks and q.ends_at_s - q.starts_at_s > 1800 do
        Orbital.MissionAnalysis.Opportunity.Runner.group_spans(
          spans,
          q.starts_at_s,
          q.ends_at_s,
          policy.max_check_step_s
        )
      else
        [spans]
      end

    Enum.reduce_while(groups, <<0>>, fn group, acc ->
      work = pack_request({q, session, group, inside})
      <<_::32, result::binary>> = KernelV5.search(source, controls, work)

      case result do
        <<0, records::binary>> -> {:cont, <<acc::binary, records::binary>>}
        # An isolated group cannot spend more observations than its budget.
        <<6>> -> {:halt, <<1>>}
        failure -> {:halt, failure}
      end
    end)
  end

  defp pack(spans), do: for({a, b} <- spans, into: <<>>, do: <<a::float, b::float>>)

  defp decode(data, session, policy, duration, ids, empty) do
    groups = groups(data, {session, policy, duration, ids}, [])
    all = Enum.flat_map(groups, & &1.windows)
    accepted = Enum.filter(all, &(&1["status"] == "accepted"))

    status =
      cond do
        not Enum.any?(groups, & &1.unknown) -> "complete_under_search_policy"
        accepted == [] -> "unknown"
        true -> "partial_under_search_policy"
      end

    counts =
      Enum.reduce(groups, %{"evaluated" => 0, "feasible" => 0, "failures" => %{}}, fn g, c ->
        %{
          "evaluated" => c["evaluated"] + g.evaluated,
          "feasible" => c["feasible"] + g.feasible,
          "failures" => Map.merge(c["failures"], g.failures, fn _, x, y -> x + y end)
        }
      end)

    {:ok, accepted, [],
     %{
       "windows" => all,
       "status" => status,
       "block_count" => length(groups),
       "fine_scanned_s" => Enum.reduce(groups, empty, &(&1.fine + &2)),
       "total_evaluation_count" => Enum.sum(Enum.map(groups, & &1.spent)),
       "block_sample_counts" => counts
     }}
  end

  defp groups(<<>>, _, acc), do: Enum.reverse(acc)

  defp groups(
         <<unknown, s::32, f::32, es::32, ef::32, evaluated::32, feasible::32,
           fail::binary-size(44), fine::float, skipped::float, ng::32, rest::binary>>,
         {_, _, _, ids} = ctx,
         acc
       ) do
    {gaps, <<nw::32, tail::binary>>} = Enum.map_reduce(1..ng//1, rest, fn _, b -> gap(b, ids) end)
    {windows, tail} = Enum.map_reduce(1..nw//1, tail, fn _, b -> window(b, ctx) end)

    failures =
      for {n, i} <- Enum.with_index(for(<<v::32 <- fail>>, do: v)),
          n > 0,
          into: %{},
          do: {elem(ids, i), n}

    group = %{
      unknown: unknown == 1,
      spent: s + f + es + ef,
      fine: fine,
      evaluated: evaluated,
      feasible: feasible,
      failures: failures,
      windows: windows,
      source: s,
      functions: f,
      endpoints: {es, ef},
      skipped: skipped,
      gaps: gaps
    }

    groups(tail, ctx, [group | acc])
  end

  @issues {nil, "unknown_scan_endpoint", "nonisolated_or_underresolved_zero",
           "root_function_unknown", "window_function_unknown", "observed_condition_contradiction",
           "observed_unknown_inside_event_bracket", "open_constraint_contact",
           "unresolved_crossings_observed_by_window_midpoint"}

  defp gap(<<a::float, b::float, reason, data::binary>>, ids) do
    {extra, bytes} =
      case {reason, data} do
        {8, <<t::float, v::float, x::float, y::float, tail::binary>>} ->
          {%{
             "midpoint_s" => t,
             "midpoint_value" => v,
             "scan_start_value" => x,
             "scan_end_value" => y
           }, tail}

        _ ->
          {%{}, data}
      end

    <<n, keys::binary-size(n), rest::binary>> = bytes

    g =
      Map.merge(extra, %{
        "starts_at_s" => a,
        "ends_at_s" => b,
        "constraints" => for(<<i <- keys>>, do: elem(ids, i))
      })

    {if(reason == 0, do: g, else: Map.put(g, "reason", elem(@issues, reason))), rest}
  end

  defp window(<<0, count::32, rest::binary>>, {session, policy, duration, ids}) do
    {a, entry, rest} = edge(rest, ids, :entry, policy.time_tolerance_s)

    {b, exit, <<x::binary-size(261), y::binary-size(261), rest::binary>>} =
      edge(rest, ids, :exit, policy.time_tolerance_s)

    w =
      Windows.apply_margins(
        %{"starts_at_s" => a, "ends_at_s" => b, "entry" => entry, "exit" => exit},
        policy,
        duration
      )

    checks = [
      Illumination.endpoint(x, session, w["starts_at_s"]),
      Illumination.endpoint(y, session, w["ends_at_s"])
    ]

    {Map.merge(w, %{"sample_count" => count, "endpoint_checks" => checks}), rest}
  end

  defp window(<<code, rest::binary>>, _),
    do: {%{"status" => "rejected", "reason" => elem(@reasons, code)}, rest}

  defp edge(<<time::float, clips::16, n, rest::binary>>, ids, side, tol) do
    {roots, <<unknown, rest::binary>>} =
      Enum.map_reduce(1..n//1, rest, fn _, <<i, a::float, b::float, t::float, tail::binary>> ->
        bracket = %{
          "kind" => "estimated_event",
          "estimate_s" => t,
          "bracket_start_s" => a,
          "bracket_end_s" => b,
          "midpoint_time_bound_s" => (b - a) / 2,
          "timing_target" => "event_function_zero"
        }

        {{i, Windows.edge(bracket, t, side, elem(ids, i), tol)}, tail}
      end)

    if unknown == 1 do
      {g, rest} = gap(rest, ids)

      {time,
       [
         %{
           "constraint_id" => "unknown_region",
           "kind" => "known_side_of_unknown_interval",
           "inside_at_s" => time,
           "unknown_interval" => g
         }
       ], rest}
    else
      clips_by_id =
        for i <- 0..10, (clips &&& 1 <<< i) != 0 do
          {i, Windows.edge(%{"kind" => "scan_or_search_clip"}, time, side, elem(ids, i), tol)}
        end

      edges = Enum.map(Enum.sort(roots ++ clips_by_id), &elem(&1, 1))

      edges =
        if (clips &&& 2048) != 0,
          do: [%{"constraint_id" => "request_or_coverage", "kind" => "search_clip"} | edges],
          else: edges

      {time, edges, rest}
    end
  end
end
