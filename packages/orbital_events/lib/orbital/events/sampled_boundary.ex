defmodule Orbital.Events.SampledBoundary do
  @moduledoc false
  alias Orbital.Events.BoundaryRoot

  def map(items, fun) do
    Enum.reduce_while(items, {:ok, []}, fn item, {:ok, acc} ->
      case fun.(item) do
        {:ok, result} -> {:cont, {:ok, [result | acc]}}
        error -> {:halt, error}
      end
    end)
    |> case do
      {:ok, values} -> {:ok, Enum.reverse(values)}
      error -> error
    end
  end

  def windows(events, _, _, :linear, _, _, _), do: {:ok, events}

  def windows(events, samples, dense, controls, model, margin_key, evaluate) do
    samples = List.to_tuple(samples)

    refine = fn detail ->
      a = elem(samples, detail.before_sample_index)
      b = elem(samples, detail.after_sample_index)

      BoundaryRoot.solve(
        a.state,
        b.state,
        Map.fetch!(a, margin_key),
        Map.fetch!(b, margin_key),
        dense,
        evaluate,
        model,
        controls
      )
    end

    map(events, fn event ->
      with {:ok, event} <-
             edge(event, :starts_at, :start_boundary, :start_boundary_detail, refine),
           {:ok, event} <- edge(event, :ends_at, :end_boundary, :end_boundary_detail, refine) do
        details = [event.metadata.start_boundary_detail, event.metadata.end_boundary_detail]
        root_details = Enum.filter(details, & &1.root_solved)
        metadata = Map.merge(event.metadata, window_metadata(root_details, dense, model))

        metadata =
          if Map.has_key?(metadata, :known_limits),
            do:
              Map.update!(metadata, :known_limits, &List.delete(&1, :refinement_not_root_solved)),
            else: metadata

        {:ok, %{event | metadata: metadata}}
      end
    end)
  end

  defp window_metadata([], _dense, _model), do: clipped_metadata()

  defp window_metadata(details, dense, model) do
    count = length(details)

    metadata = %{
      root_solver: :chandrupatla,
      interpolation: BoundaryRoot.interpolation(dense),
      boundary_refinement: model,
      event_timing_policy: :sampled_state_bracketed_root_refinement,
      root_refined_boundary_count: count,
      clipped_boundary_count: 2 - count
    }

    case details do
      [first, last] ->
        Map.merge(metadata, %{
          confidence: :bounded_root_in_interpolated_state,
          event_time_tolerance_s: max(first.event_time_tolerance_s, last.event_time_tolerance_s)
        })

      [_] ->
        Map.put(metadata, :confidence, :mixed_root_refined_and_sample_clipped)
    end
  end

  def clipped_metadata do
    %{
      interpolation: :clipped_to_sample,
      boundary_refinement: :clipped_to_sample,
      confidence: :sampled_clipped_no_root,
      root_refined_boundary_count: 0,
      clipped_boundary_count: 2
    }
  end

  defp edge(event, epoch_key, edge_key, detail_key, refine) do
    detail = Map.fetch!(event.metadata, detail_key)

    if Map.has_key?(detail, :before_sample_index) do
      with {:ok, root} <- refine.(detail) do
        detail =
          detail
          |> Map.merge(root.assumptions)
          |> Map.put(:interpolation_fraction, root.interpolation_fraction)

        metadata =
          event.metadata |> Map.put(edge_key, :root_refined) |> Map.put(detail_key, detail)

        {:ok, event |> Map.put(epoch_key, root.epoch) |> Map.put(:metadata, metadata)}
      end
    else
      {:ok, event}
    end
  end
end
