defmodule Orbital.Estimation.FrozenMeasurement do
  @moduledoc false
  # Pre-migration model composition, independent of native preparation and dispatch.
  alias Orbital.Estimation.{GNSS, Measurement}
  alias Orbital.Estimation.Station.{Differential, Geometry}
  alias Orbital.Astro.FrameTransform
  alias Orbital.Astro.FrameTransform.Prepared
  alias Orbital.Foundation.{Epoch, Frame, Matrix}

  def prepare(%GNSS{value: value} = fix, context) when is_list(value) do
    n = length(fix.value)

    with true <-
           n in [3, 6] and Matrix.vector?(fix.value, n) and Matrix.shape?(fix.covariance, n, n),
         {:ok, epoch} <- Epoch.convert(fix.epoch, context.state.epoch.scale, context.time_options),
         {:ok, t, inverse} <-
           transform(fix.frame, context.state.frame, epoch, context.frame_policy, n),
         {:ok, raw_lower} <- if(t, do: Matrix.cholesky(fix.covariance, n), else: {:ok, nil}) do
      h = Enum.take(Matrix.identity(6), n)
      units = Enum.take([:km, :km, :km, :km_s, :km_s, :km_s], n)

      {y, cov} =
        if t,
          do: {Matrix.mv(t, fix.value), Matrix.sandwich(t, fix.covariance)},
          else: {fix.value, fix.covariance}

      {:ok,
       %Measurement{
         propagation_epoch: epoch,
         epochs: [epoch],
         observed: y,
         covariance: cov,
         epoch: fix.epoch,
         frame: fix.frame,
         units: units,
         type: if(n == 3, do: :gnss_position, else: :gnss_pv),
         raw_transform: inverse,
         raw_lower: raw_lower,
         data: h,
         enabled: fix.enabled,
         track_id: fix.track_id,
         id: fix.id
       }}
    else
      false -> {:error, :invalid_gnss_fix}
      error -> error
    end
  end

  def prepare(_, _), do: {:error, :invalid_gnss_fix}

  defp transform(%Frame{} = frame, frame, _, _, _), do: {:ok, nil, nil}

  defp transform(src, dst, epoch, policy, n) do
    policy = if is_function(policy, 1), do: policy.(epoch), else: policy

    with {:ok, t} <- FrameTransform.prepare(src, dst, epoch, policy),
         do: {:ok, matrix(t, n), matrix(Prepared.inverse(t), n)}
  end

  defp matrix(t, n) do
    for basis <- Matrix.identity(n) do
      {r, v} = Enum.split(basis, 3)

      {r, v} =
        Prepared.apply(t, List.to_tuple(r), List.to_tuple(if(v == [], do: [0, 0, 0], else: v)))

      Enum.take(Tuple.to_list(r) ++ Tuple.to_list(v), n)
    end
    |> Matrix.transpose()
  end

  def evaluate(%Measurement{data: {o, sites, bindings}} = m, states, params) do
    with {:ok, y, blocks} <- predict(m.epochs, o, sites, states) do
      pred =
        Enum.zip_with(y, bindings, fn val, b ->
          if b, do: val + Map.fetch!(params, elem(b, 0)), else: val
        end)

      direct =
        Map.new(m.parameters, fn {key, _} ->
          {key, Enum.map(bindings, fn b -> if b && elem(b, 0) == key, do: 1, else: 0 end)}
        end)

      {:ok, %{predicted: pred, state_partials: blocks, parameter_partials: direct}}
    end
  end

  defp sample(t, o, sites, states) do
    angle = o.kind in [:azel, :radec]
    path = if angle, do: :downlink, else: o.path
    factor = if !angle and o.scaling == :half, do: 0.5, else: 1

    with {:ok, ds} <- Geometry.evaluate(Map.fetch!(states, t), sites[t], path, o.kind) do
      ds = Enum.map(ds, &Differential.mul(&1, factor))
      {:ok, Enum.map(ds, &Differential.value/1), Enum.map(ds, &Differential.row/1)}
    end
  end

  defp predict([t], o, sites, states) do
    with {:ok, v, h} <- sample(t, o, sites, states), do: {:ok, v, [{t, h}]}
  end

  defp predict([s, e], o, sites, states) do
    with {:ok, [a], [ha]} <- sample(s, o, sites, states),
         {:ok, [b], [hb]} <- sample(e, o, sites, states) do
      dt = Epoch.diff(e, s)
      {:ok, [(b - a) / dt], [{s, [Enum.map(ha, &(-&1 / dt))]}, {e, [Enum.map(hb, &(&1 / dt))]}]}
    end
  end
end
