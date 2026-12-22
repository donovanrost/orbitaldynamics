defmodule Orbital.Estimation.Evidence.Statistics do
  @moduledoc false
  alias Orbital.Artifact.Encoding
  alias Orbital.Foundation.Epoch

  def groups(records) do
    records
    |> Enum.flat_map(fn r ->
      group = Map.take(r, [:type, :frame, :units, :station_id])
      [{group, r} | if(r.track_id, do: [{Map.put(group, :track_id, r.track_id), r}], else: [])]
    end)
    |> Enum.group_by(&elem(&1, 0), &elem(&1, 1))
    |> Enum.sort_by(&elem(&1, 0))
    |> Enum.map(fn {key, rows} ->
      accepted = Enum.filter(rows, &(&1.status == :accepted))
      initial = List.duplicate({0, 0.0, 0.0, 0.0, 0.0}, length(key.units))

      sums =
        Enum.reduce(accepted, initial, fn r, acc ->
          Enum.zip_with([acc, r.raw, r.whitened], fn [{n, mean, m2, ss, ws}, x, w] ->
            delta = x - mean
            avg = mean + delta / (n + 1)
            {n + 1, avg, m2 + delta * (x - avg), ss + x * x, ws + w * w}
          end)
        end)

      components =
        Enum.map(sums, fn
          {0, _, _, _, _} ->
            %{count: 0}

          {n, m, m2, ss, ws} ->
            %{
              count: n,
              mean: m,
              population_sd: :math.sqrt(max(m2, 0) / n),
              rms: :math.sqrt(ss / n),
              whitened_rms: :math.sqrt(ws / n)
            }
        end)

      %{group: key, counts: Enum.frequencies_by(rows, & &1.status), components: components}
      |> maybe_nis(rows)
      |> Encoding.encode_value()
    end)
  end

  defp maybe_nis(map, [%{innovation_covariance: _} | _] = rows), do: Map.put(map, :nis, nis(rows))
  defp maybe_nis(map, _), do: map

  def nis(rows) do
    Enum.reduce(rows, %{count: 0, sum: 0.0, dimensions: 0}, fn r, acc ->
      if is_number(r.mahalanobis_squared),
        do: %{
          count: acc.count + 1,
          sum: acc.sum + r.mahalanobis_squared,
          dimensions: acc.dimensions + length(r.units)
        },
        else: acc
    end)
  end

  def summary(records, state, axes) do
    used = Enum.filter(records, &(&1.status == :accepted))

    times =
      used |> Enum.map(& &1.propagation_epoch) |> Enum.sort(Epoch)

    epoch = state.epoch
    n = Enum.sum(Enum.map(used, &length(&1.units)))

    %{
      observations_available: length(records),
      observations_used: length(used),
      actual_od_span_s: if(times != [], do: Epoch.diff(List.last(times), hd(times))),
      time_since_first_used_s: if(times != [], do: Epoch.diff(epoch, hd(times))),
      time_since_last_used_s: if(times != [], do: Epoch.diff(epoch, List.last(times))),
      maximum_gap_s:
        Enum.zip_with(times, Enum.drop(times, 1), &Epoch.diff(&2, &1)) |> Enum.max(fn -> nil end),
      weighted_rms:
        if(n > 0, do: :math.sqrt(Enum.sum(Enum.map(used, & &1.mahalanobis_squared)) / n)),
      solve_states: axes,
      sensors:
        records
        |> Enum.map(& &1.station_id)
        |> Enum.reject(&is_nil/1)
        |> Enum.uniq()
        |> Enum.sort(),
      data_types: records |> Enum.map(& &1.type) |> Enum.uniq() |> Enum.sort()
    }
    |> maybe_nis(records)
  end
end
