defmodule Orbital.Estimation.GNSS do
  @moduledoc """
  Onboard centre-of-mass navigation fixes, with clock-corrected epochs.
  Position is in km and velocity in km/s. Supply covariance in the input frame.
  """
  @behaviour Orbital.Estimation.Measurement
  alias Orbital.Estimation.Measurement
  alias Orbital.Foundation.Matrix
  alias Orbital.Astro.FrameTransform
  alias Orbital.Astro.FrameTransform.Prepared
  alias Orbital.Foundation.{Epoch, Frame}
  @enforce_keys [:epoch, :frame, :value, :covariance]
  defstruct @enforce_keys ++ [id: nil, enabled: true, track_id: nil]

  def position(epoch, frame, {_, _, _} = r, covariance, opts \\ []),
    do: new(epoch, frame, Tuple.to_list(r), covariance, opts)

  def pv(epoch, frame, {_, _, _} = r, {_, _, _} = v, covariance, opts \\ []),
    do: new(epoch, frame, Tuple.to_list(r) ++ Tuple.to_list(v), covariance, opts)

  defp new(epoch, frame, value, covariance, opts),
    do:
      struct!(
        __MODULE__,
        Keyword.merge(opts, epoch: epoch, frame: frame, value: value, covariance: covariance)
      )

  def noise(position_sigma), do: diagonal([position_sigma, position_sigma, position_sigma])

  def noise(position_sigma, velocity_sigma, correlation \\ 0.0) when abs(correlation) < 1 do
    sigmas = List.duplicate(position_sigma, 3) ++ List.duplicate(velocity_sigma, 3)

    for {row, i} <- Enum.with_index(diagonal(sigmas)) do
      List.replace_at(row, rem(i + 3, 6), correlation * position_sigma * velocity_sigma)
    end
  end

  defp diagonal(sigmas) do
    if not Enum.all?(sigmas, &(is_number(&1) and &1 > 0)),
      do: raise(ArgumentError, "positive standard deviations required")

    for {s, i} <- Enum.with_index(sigmas),
        do: List.replace_at(List.duplicate(0.0, length(sigmas)), i, s * s)
  end

  @impl true
  def prepare(%__MODULE__{value: value} = fix, context) when is_list(value) do
    n = length(fix.value)

    with true <-
           n in [3, 6] and Matrix.vector?(fix.value, n) and Matrix.shape?(fix.covariance, n, n),
         {:ok, epoch} <- Epoch.convert(fix.epoch, context.state.epoch.scale, context.time_options),
         {:ok, t} <-
           transform(fix.frame, context.state.frame, epoch, context.frame_policy),
         {:ok, raw_lower} <- if(t, do: Matrix.cholesky(fix.covariance, n), else: {:ok, nil}) do
      h = Enum.take(Matrix.identity(6), n)
      units = Enum.take([:km, :km, :km, :km_s, :km_s, :km_s], n)

      {y, cov, inverse} =
        if t do
          # Only the observation carries the origin offset. Residuals and
          # covariance use the linear part in both directions.
          linear = %{t | offset: nil}
          jacobian = matrix(linear, n)
          value = if t.offset, do: apply_to(t, fix.value), else: Matrix.mv(jacobian, fix.value)
          {value, Matrix.sandwich(jacobian, fix.covariance), matrix(Prepared.inverse(linear), n)}
        else
          {fix.value, fix.covariance, nil}
        end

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

  defp transform(%Frame{} = frame, frame, _, _), do: {:ok, nil}

  defp transform(src, dst, epoch, policy) do
    policy = if is_function(policy, 1), do: policy.(epoch), else: policy
    FrameTransform.prepare(src, dst, epoch, policy)
  end

  defp matrix(t, n), do: Matrix.identity(n) |> Enum.map(&apply_to(t, &1)) |> Matrix.transpose()

  defp apply_to(t, [x, y, z]), do: Tuple.to_list(Prepared.position(t, {x, y, z}))

  defp apply_to(t, [x, y, z, u, v, w]) do
    {r, v} = Prepared.apply(t, {x, y, z}, {u, v, w})
    Tuple.to_list(r) ++ Tuple.to_list(v)
  end

  @impl true
  def evaluate(%Measurement{epochs: [t], data: h}, states, _) do
    state = Map.fetch!(states, t)
    y = Tuple.to_list(state.position_km) ++ Tuple.to_list(state.velocity_km_s)

    {:ok,
     %{predicted: Enum.take(y, length(h)), state_partials: [{t, h}], parameter_partials: %{}}}
  end
end
