defmodule Orbital.MissionAnalysis.Opportunity.Runner do
  @moduledoc false
  alias Orbital.{Foundation.Epoch, Events.EventSearch}
  alias Orbital.Events.EventSearch.Source
  alias Orbital.MissionAnalysis.Opportunity.{Windows, Functions, Endpoints}

  def run(asset, request, session, refinement, policy, include_samples? \\ true) do
    summary? = include_samples? == :summary
    include_samples? = include_samples? == true
    states = asset.trajectory.states
    first = hd(states)
    last = List.last(states)

    start = max(request.starts_at_s, Orbital.Foundation.Epoch.to_seconds(first.epoch))
    stop = min(request.ends_at_s, Orbital.Foundation.Epoch.to_seconds(last.epoch))

    cond do
      start >= stop ->
        {:ok, [], [], %{"status" => "no_state_coverage", "windows" => []}}

      not function_exported?(request.model, :opportunity_functions, 3) ->
        {:ok, [], [], %{"status" => "model_opportunity_constraints_unavailable", "windows" => []}}

      true ->
        bound =
          if not include_samples?,
            do:
              Orbital.MissionAnalysis.Screening.exclusion(
                refinement,
                asset,
                session,
                request
              )

        if bound do
          {:ok, [], [],
           %{
             "status" => "excluded_by_visibility_bound",
             "windows" => [],
             "searched_window" => %{"starts_at_s" => start, "ends_at_s" => stop},
             "refined_visibility_bound" => bound,
             "total_evaluation_count" => 0
           }}
        else
          case summary? && Map.get(refinement.batch_results, request.id) do
            decode when is_function(decode, 1) ->
              decode.(session)

            _ ->
              source =
                Source.new!(
                  fn t -> refinement.state_at.(asset, t) end,
                  first.epoch,
                  last.epoch,
                  first.frame,
                  %{
                    "evaluation" => "planning_runtime_state_sampler",
                    "asset_id" => asset.id,
                    "trajectory_assumptions" => asset.trajectory.assumptions
                  }
                )

              search(
                asset,
                request,
                session,
                refinement,
                policy,
                source,
                start,
                stop,
                include_samples?,
                summary?
              )
          end
        end
    end
  end

  defp search(
         asset,
         request,
         session,
         refinement,
         policy,
         source,
         start,
         stop,
         include_samples?,
         summary?
       ) do
    intervals =
      unless include_samples?,
        do:
          Orbital.MissionAnalysis.Screening.candidate_intervals(
            refinement,
            asset,
            session,
            request
          )

    interiors =
      if summary?,
        do:
          Orbital.MissionAnalysis.Screening.certified_interiors(
            refinement,
            asset,
            session,
            request
          ),
        else: []

    run = fn spans ->
      search_intervals(
        request,
        session,
        refinement,
        policy,
        source,
        start,
        stop,
        include_samples?,
        summary?,
        spans,
        interiors
      )
    end

    cond do
      intervals == [] and summary? and
          (refinement.time_blocks or refinement.summarize_empty_intervals) ->
        {:ok, [], [],
         %{
           "status" => "complete_under_search_policy",
           "windows" => [],
           "searched_scan_intervals" => [],
           "total_evaluation_count" => 0
         }}

      refinement.time_blocks and summary? and is_list(intervals) and stop - start > 1800 ->
        search_blocks(intervals, start, stop, policy.max_check_step_s, run)

      true ->
        run.(intervals)
    end
  end

  @doc false
  def group_spans(intervals, start, stop, step) do
    groups = for {a, b} <- intervals, b >= start and a <= stop, do: {max(a, start), min(b, stop)}

    Enum.reduce(groups, [], fn {a, b}, acc ->
      case acc do
        [[{_, r} | _] = group | tail] when a - r <= 3 * step -> [[{a, b} | group] | tail]
        _ -> [[{a, b}] | acc]
      end
    end)
    |> Enum.reverse()
    |> Enum.map(&Enum.reverse/1)
  end

  # Retain the original cadence origin, full source and lookback. Only split in
  # certified gaps wider than two grid cells; no bracket or window spans that gap.
  defp search_blocks(intervals, start, stop, step, run) do
    groups = group_spans(intervals, start, stop, step)

    initial = %{
      windows: [],
      checked: [],
      evaluated: 0,
      feasible: 0,
      failures: %{},
      count: 0,
      scanned_s: 0.0,
      unknown: false
    }

    Enum.reduce_while(groups, {:ok, initial}, fn group, {:ok, acc} ->
      case run.(group) do
        {:ok, windows, samples, evidence} ->
          failures = for s <- samples, c <- s["checks"], not c["passed"], do: c["id"]

          {:cont,
           {:ok,
            %{
              acc
              | windows: [windows | acc.windows],
                checked: [evidence["windows"] | acc.checked],
                scanned_s: acc.scanned_s + evidence["fine_scanned_s"],
                count: acc.count + evidence["total_evaluation_count"],
                evaluated: acc.evaluated + length(samples),
                feasible: acc.feasible + Enum.count(samples, & &1["feasible"]),
                failures:
                  Map.merge(acc.failures, Enum.frequencies(failures), fn _, a, b -> a + b end),
                unknown:
                  acc.unknown or evidence["status"] in ["unknown", "partial_under_search_policy"]
            }}}

        error ->
          {:halt, error}
      end
    end)
    |> case do
      {:ok, acc} ->
        windows = acc.windows |> Enum.reverse() |> List.flatten()

        status =
          cond do
            not acc.unknown -> "complete_under_search_policy"
            windows == [] -> "unknown"
            true -> "partial_under_search_policy"
          end

        {:ok, windows, [],
         %{
           "status" => status,
           "windows" => acc.checked |> Enum.reverse() |> List.flatten(),
           "block_count" => length(groups),
           "fine_scanned_s" => acc.scanned_s,
           "total_evaluation_count" => acc.count,
           "block_sample_counts" => %{
             "evaluated" => acc.evaluated,
             "feasible" => acc.feasible,
             "failures" => acc.failures
           }
         }}

      error ->
        error
    end
  end

  defp search_intervals(
         request,
         session,
         refinement,
         policy,
         source,
         start,
         stop,
         include_samples?,
         summary?,
         intervals,
         interiors
       ) do
    with {:ok, evaluation, functions, lookup, decode, failures} <-
           observations(request.model, session, source, refinement, include_samples?),
         :ok <- validate_functions(functions),
         {:ok, report} <-
           EventSearch.run(
             source,
             [evaluation | functions],
             sample_check:
               {evaluation.id,
                fn f, sample, value -> verify_margin!(f, lookup.(sample, f.id), value) end},
             candidate_intervals: intervals,
             certified_interiors: interiors,
             starts_at: Epoch.new!(start, request.time_scale),
             ends_at: Epoch.new!(stop, request.time_scale),
             max_check_step_s: policy.max_check_step_s,
             time_tolerance_s: policy.time_tolerance_s,
             max_iterations: policy.max_iterations,
             max_evaluations: policy.max_evaluations,
             include_samples: include_samples?,
             record_function_observations: [evaluation.id]
           ) do
      composition = Windows.compose(report, policy, request.duration_s)

      samples =
        samples(
          report["function_observations"],
          composition["windows"],
          decode,
          if(summary?, do: failures)
        )

      spent = report["source_query_count"] + report["function_evaluation_count"]

      with {:ok, checked, endpoints, counts} <-
             Endpoints.check(
               composition["windows"],
               evaluation,
               source,
               policy.max_evaluations - spent,
               decode
             ) do
        samples =
          (samples ++ endpoints) |> Enum.sort_by(& &1["epoch_s"])

        # Audit every cached complete-model evaluation, including nested root
        # refinement and midpoint queries, before emitting schedulable windows.
        checked =
          for w <- checked do
            contradicted =
              Enum.any?(
                samples,
                &(&1["epoch_s"] >= w["starts_at_s"] and &1["epoch_s"] <= w["ends_at_s"] and
                    not &1["feasible"])
              )

            if w["status"] == "accepted" and contradicted,
              do:
                Map.merge(w, %{
                  "status" => "rejected",
                  "reason" => "observed_model_contradiction",
                  "first_contradiction" =>
                    Enum.find(
                      samples,
                      &(&1["epoch_s"] >= w["starts_at_s"] and &1["epoch_s"] <= w["ends_at_s"] and
                          not &1["feasible"])
                    )
                }),
              else: w
          end

        composition = Map.put(composition, "windows", checked)

        windows =
          for w <- checked, w["status"] == "accepted" do
            count =
              Enum.count(
                samples,
                &(&1["feasible"] and &1["epoch_s"] >= w["starts_at_s"] and
                    &1["epoch_s"] <= w["ends_at_s"])
              )

            Map.put(w, "sample_count", count)
          end

        # All scalar, endpoint and complete-model contradiction audits above
        # consume the full observations. Only then release dense diagnostics,
        # before the next asset/request pair is analyzed.
        report = retain_report(report, include_samples?)

        {:ok, windows, samples,
         Map.merge(composition, %{
           "status" =>
             if(report["status"] == "unknown" and windows != [],
               do: "partial_under_search_policy",
               else: report["status"]
             ),
           "fine_scanned_s" =>
             case Map.fetch(report, "searched_scan_intervals") do
               {:ok, spans} -> Enum.sum(for s <- spans, do: s["ends_at_s"] - s["starts_at_s"])
               :error -> stop - start
             end - (report["certified_grid_gap_s"] || 0),
           "event_search" => report,
           "diagnostic_retention" => retention(samples, include_samples?),
           "requested_window" => %{
             "starts_at_s" => request.starts_at_s,
             "ends_at_s" => request.ends_at_s
           },
           "searched_window" => %{"starts_at_s" => start, "ends_at_s" => stop},
           "endpoint_budget_counts" => %{
             "source_queries" => counts.source_queries,
             "function_evaluations" => counts.function_evaluations
           },
           "total_evaluation_count" => spent + counts.source_queries + counts.function_evaluations
         })}
      end
    end
  end

  # Observations are time ordered. Retain full evidence for the earliest example
  # of each failure and for every possible contradiction in an accepted window.
  # Other internal samples contribute only feasibility and failed-check counts.
  defp samples(rows, windows, decode, failures) do
    accepted = Enum.filter(windows, &(&1["status"] == "accepted"))

    Enum.map_reduce(rows, MapSet.new(), fn row, seen ->
      epoch = row["epoch_s"]

      {sample, seen} =
        case row["metadata"] do
          nil ->
            {%{
               "feasible" => false,
               "checks" => [%{"id" => "event_evaluation_unknown", "passed" => false}],
               "metrics" => %{}
             }, seen}

          metadata when is_nil(failures) ->
            {decode.(metadata), seen}

          metadata ->
            ids = failures.(metadata)

            detailed? =
              Enum.any?(ids, &(not MapSet.member?(seen, &1))) or
                (ids != [] and
                   Enum.any?(accepted, &(epoch >= &1["starts_at_s"] and epoch <= &1["ends_at_s"])))

            if detailed? do
              {decode.(metadata), Enum.reduce(ids, seen, &MapSet.put(&2, &1))}
            else
              {%{
                 "feasible" => metadata["feasible"],
                 "checks" => Enum.map(ids, &%{"id" => &1, "passed" => false})
               }, seen}
            end
        end

      {Map.put(sample, "epoch_s", epoch), seen}
    end)
    |> elem(0)
  end

  defp retain_report(report, false), do: Map.delete(report, "function_observations")

  defp retain_report(report, true) do
    Map.update!(report, "results", fn rows ->
      Enum.map(rows, fn row ->
        Map.update!(row, "scan_samples", fn scans ->
          Enum.map(scans, fn scan ->
            Map.update(scan, "metadata", %{}, &Map.delete(&1, "evaluation"))
          end)
        end)
      end)
    end)
  end

  defp retention(samples, include?) do
    examples =
      Enum.reduce(samples, %{}, fn sample, examples ->
        Enum.reduce(sample["checks"], examples, fn check, acc ->
          if check["passed"], do: acc, else: Map.put_new(acc, check["id"], sample)
        end)
      end)

    %{
      "mode" => if(include?, do: "full", else: "compact"),
      "audited_model_sample_count" => length(samples),
      "first_failed_check_samples" => examples,
      "limits" =>
        "All observed model samples audited before retention; compact mode omits dense scan/model observations, retaining outcomes, bounds, unknown intervals, counters and first failure per check. Not a continuous-feasibility proof."
    }
  end

  defp observations(model, session, source, refinement, include?) do
    lookback = refinement.tracking_lookback_s

    if not include? and function_exported?(model, :compact_opportunity, 4) do
      model.compact_opportunity(session, source, lookback, refinement.batch_scan)
    else
      with {:ok, functions} <- model.opportunity_functions(session, source, lookback),
           :ok <- validate_functions(functions) do
        ids = Enum.map(functions, & &1.id)

        evaluation =
          Functions.evaluator(model, session, source, lookback, ids, refinement.batch_scan)

        {:ok, evaluation, functions, &Functions.find_check/2, &Function.identity/1, nil}
      end
    end
  end

  defp verify_margin!(function, check, value) do
    strict = function.assumptions["strict_condition"] == true

    unless strict == (check["margin_comparison"] == "strict_min"),
      do:
        raise(
          ArgumentError,
          "opportunity strict declaration disagrees with complete model check #{function.id}"
        )

    eligible =
      case {function.condition, strict} do
        {:nonnegative, true} -> value > 0
        {:nonnegative, false} -> value >= 0
        {:nonpositive, true} -> value < 0
        {:nonpositive, false} -> value <= 0
      end

    unless check["passed"] == eligible,
      do:
        raise(
          ArgumentError,
          "opportunity scalar disagrees with complete model check #{function.id}"
        )

    :ok
  end

  defp validate_functions(fs) do
    if is_list(fs) and length(fs) in 1..31 and
         Enum.all?(
           fs,
           &match?(
             %Orbital.Events.EventSearch.Function{condition: c, direction: :any}
             when c in [:nonnegative, :nonpositive],
             &1
           )
         ), do: :ok, else: {:error, :opportunity_functions_must_declare_conditions}
  end
end
