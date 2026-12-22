defmodule Orbital.MissionAnalysis.Opportunity.Functions do
  @moduledoc "Shared model-evaluation adapter for named scalar margins and explicit known-value guards."
  alias Orbital.Events.EventSearch.{Function, Source}
  alias Orbital.MissionAnalysis.Evaluation

  @doc "Build all required constraint functions; overrides supply explicit continuous geometric margins."
  def from_evaluation(model, session, source, lookback, specs, overrides \\ %{}) do
    ids = Enum.map(specs, &elem(&1, 0))
    evaluation = evaluator(model, session, source, lookback, ids)
    from_observation(evaluation, lookback, specs, overrides, &find_check/2)
  end

  @doc false
  def find_check(sample, id), do: Enum.find(sample["checks"], &(&1["id"] == id))

  @doc false
  def margin_condition, do: :nonnegative

  @doc false
  def from_observation(evaluation, lookback, specs, overrides, lookup) do
    specs =
      Enum.map(specs, fn
        {id, unit, tol} -> {id, unit, tol, false}
        {_, _, _, _} = s -> s
      end)

    ids = Enum.map(specs, &elem(&1, 0))

    unless length(ids) in 1..32 and length(ids) == length(Enum.uniq(ids)),
      do: raise(ArgumentError, "unique complete opportunity constraint declarations required")

    for {id, unit, tolerance, strict} <- specs do
      Function.new!(
        id,
        fn state ->
          with {:ok, _, _, sample} <- Function.call(evaluation, state) do
            check = lookup.(sample, id)

            unless strict == (check["margin_comparison"] == "strict_min"),
              do: raise(ArgumentError, "strict constraint declaration mismatch for #{id}")

            output =
              case Map.fetch(overrides, id) do
                {:ok, callback} -> callback.(state, sample, check)
                :error -> margin(check, unit)
              end

            case output do
              {:ok, value, rate, metadata} ->
                expected =
                  if check["margin_comparison"] == "strict_min", do: value > 0, else: value >= 0

                unless expected == check["passed"],
                  do: raise(ArgumentError, "constraint margin disagrees with model check #{id}")

                metadata = Map.put(metadata, "check_id", id)

                {:ok, value, rate, metadata}

              other ->
                other
            end
          end
        end,
        units: unit,
        value_tolerance: tolerance,
        condition: margin_condition(),
        assumptions: %{
          "strict_condition" => strict,
          "source" => "complete_named_model_checks",
          "fixed_lookback_s" => lookback,
          "limits" =>
            "guards become unknown when prerequisites are unavailable; scalar margins must be continuous on their declared known domain"
        }
      )
    end
  end

  @doc false
  def evaluator(model, session, source, lookback, ids, batch? \\ false) do
    evaluate =
      if function_exported?(model, :evaluate_raw, 3),
        do: &model.evaluate_raw/3,
        else: &model.evaluate/3

    batch =
      if batch? and function_exported?(model, :evaluate_batch, 2), do: &model.evaluate_batch/2

    observation_function(session, source, lookback, evaluate, batch, &observation(&1, ids))
  end

  @doc false
  def observation_function(session, source, lookback, evaluate, batch_evaluate, project) do
    evaluation =
      Function.new!(
        "mission-evaluation",
        fn state ->
          with {:ok, prior} <- prior(source, state, lookback),
               {:ok, result} <- evaluate.(state, prior, session) do
            project.(result)
          end
        end,
        units: "1",
        value_tolerance: 0
      )

    if batch_evaluate do
      batch = fn states ->
        pairs = Enum.map(states, fn state -> {state, prior(source, state, lookback)} end)

        if Enum.all?(pairs, fn {_, result} -> match?({:ok, _}, result) end) do
          pairs = Enum.map(pairs, fn {state, {:ok, prior}} -> {state, prior} end)

          case batch_evaluate.(pairs, session) do
            {:items, results} ->
              {:ok,
               Enum.map(results, fn
                 {:ok, row} -> project.(row)
                 error -> error
               end)}

            {:ok, results} ->
              {:ok, Enum.map(results, project)}

            {:error, _} ->
              :scalar
          end
        else
          :scalar
        end
      end

      %{evaluation | scan_batch: batch}
    else
      evaluation
    end
  end

  defp prior(source, state, lookback) do
    t = Orbital.Foundation.Epoch.to_seconds(state.epoch) - lookback

    if t < Orbital.Foundation.Epoch.to_seconds(source.start),
      do: {:ok, nil},
      else: Source.at(source, t)
  end

  defp observation(result, ids) do
    result = Evaluation.new!(result.checks, result.metrics)

    unless Enum.sort(Enum.map(result.checks, & &1["id"])) == Enum.sort(ids),
      do:
        raise(
          ArgumentError,
          "opportunity declarations must cover every model check exactly"
        )

    {:ok, 1, nil,
     %{
       "checks" => result.checks,
       "metrics" => result.metrics,
       "feasible" => Evaluation.feasible?(result)
     }}
  end

  defp margin(%{"margin" => :null}, _), do: {:unknown, :constraint_margin_unavailable}

  defp margin(%{"margin" => value, "margin_unit" => unit}, unit) when is_number(value),
    do: {:ok, value, nil, %{}}

  defp margin(%{"margin" => _}, _), do: {:error, :constraint_margin_unit_mismatch}
  defp margin(%{"passed" => true}, "1"), do: {:ok, 1, nil, %{"guard" => "prerequisite_known"}}
  defp margin(_, "1"), do: {:unknown, :constraint_prerequisite_unavailable}
  defp margin(_, _), do: {:error, :constraint_requires_explicit_scalar_margin}
end
