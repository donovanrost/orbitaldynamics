defmodule Orbital.Estimation.GNSS do
  @moduledoc """
  Onboard centre-of-mass navigation fixes, with clock-corrected epochs.
  Position is in km and velocity in km/s. Supply covariance in the input frame.
  """
  @behaviour Orbital.Estimation.Measurement
  alias Orbital.Estimation.Measurement
  alias Orbital.Foundation.Matrix
  alias Orbital.Astro.FrameTransform
  alias Orbital.Estimation.Native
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
  def prepare(fix, context), do: hd(prepare_many([fix], context))

  @impl true
  def prepare_many(fixes, context) do
    # An arbitrary frame provider can observe every call. Finish each fix
    # before invoking it again, including on an arithmetic failure.
    if match?(%{frame_policy: policy} when is_function(policy, 1), context) do
      Enum.map(fixes, fn fix -> hd(batch([fix], context)) end)
    else
      batch(fixes, context)
    end
  end

  defp batch(fixes, ctx) do
    rows = Enum.map(fixes, &prepare_frame(&1, ctx))
    requests = for {:transform, _, _, request} <- rows, do: request

    complete(rows, requests)
  end

  defp complete(rows, []), do: rows

  defp complete(rows, requests) do
    results =
      if length(requests) <= 16,
        do: Native.gnss_small(requests),
        else: Native.gnss_batch(requests)

    {outputs, []} =
      Enum.map_reduce(rows, results, fn
        {:transform, fix, t, _}, [result | rest] -> {finish(fix, t, result), rest}
        row, rest -> {row, rest}
      end)

    outputs
  end

  defp prepare_frame(%__MODULE__{value: value} = fix, context) when is_list(value) do
    n = length(value)

    with true <- n in [3, 6] and Matrix.vector?(value, n) and Matrix.shape?(fix.covariance, n, n),
         {:ok, epoch} <- Epoch.convert(fix.epoch, context.state.epoch.scale, context.time_options),
         {:ok, t} <- transform(fix.frame, context.state.frame, epoch, context.frame_policy) do
      if t do
        {:transform, fix, epoch, {t.matrix, t.omega, t.offset, value, fix.covariance}}
      else
        finish(fix, epoch, {:ok, value, fix.covariance, nil, nil})
      end
    else
      false -> {:error, :invalid_gnss_fix}
      error -> error
    end
  end

  defp prepare_frame(_, _), do: {:error, :invalid_gnss_fix}

  defp finish(_, _, :arithmetic), do: raise(ArithmeticError)
  defp finish(_, _, :malformed), do: raise(ArgumentError, "invalid prepared GNSS transform")
  defp finish(_, _, {:error, _} = err), do: err

  defp finish(fix, epoch, {:ok, y, cov, inverse, raw_lower}) do
    n = length(y)
    h = Enum.take(Matrix.identity(6), n)
    units = Enum.take([:km, :km, :km, :km_s, :km_s, :km_s], n)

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
  end

  defp transform(%Frame{} = frame, frame, _, _), do: {:ok, nil}

  defp transform(src, dst, epoch, policy) do
    policy = if is_function(policy, 1), do: policy.(epoch), else: policy
    FrameTransform.prepare(src, dst, epoch, policy)
  end

  @impl true
  def evaluate(%Measurement{epochs: [t], data: h}, states, _) do
    state = Map.fetch!(states, t)
    y = Tuple.to_list(state.position_km) ++ Tuple.to_list(state.velocity_km_s)

    {:ok,
     %{predicted: Enum.take(y, length(h)), state_partials: [{t, h}], parameter_partials: %{}}}
  end
end
