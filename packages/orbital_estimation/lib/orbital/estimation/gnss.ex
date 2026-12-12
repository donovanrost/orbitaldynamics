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

  @impl true
  def evaluate(%Measurement{epochs: [t], data: h}, states, _) do
    state = Map.fetch!(states, t)
    y = Tuple.to_list(state.position_km) ++ Tuple.to_list(state.velocity_km_s)

    {:ok,
     %{predicted: Enum.take(y, length(h)), state_partials: [{t, h}], parameter_partials: %{}}}
  end
end
