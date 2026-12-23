defmodule Orbital.Astro.StateCovariance do
  @moduledoc """
  Cartesian orbit uncertainty at a labelled epoch. Rows are position (km), velocity
  (km/s), then dimensionless force coefficients in selector order. The square
  root may be dense: its row Gram matrix is the covariance.
  """
  alias Orbital.Astro.{FrameTransform, LocalOrbitalFrame}
  alias Orbital.Astro.FrameTransform.Prepared
  alias Orbital.Foundation.{Arguments, Epoch, Frame, Matrix, StateVector}

  @enforce_keys [:epoch, :frame, :factor, :parameters]
  defstruct @enforce_keys ++ [axes: :cartesian, kinematics: :inertial]

  def new(%StateVector{} = state, representation, parameters \\ []) do
    with true <-
           is_list(parameters) and length(parameters) <= 16 and
             Enum.uniq(parameters) == parameters and Enum.all?(parameters, &selector?/1),
         true <- Epoch.valid?(state.epoch) and Arguments.finite_number?(state.epoch.seconds),
         %Frame{} <- state.frame,
         {:ok, factor} <- factor(representation, 6 + length(parameters)) do
      {:ok,
       %__MODULE__{
         epoch: state.epoch,
         frame: state.frame,
         parameters: parameters,
         factor: factor,
         kinematics: if(state.frame == Frame.itrf(), do: :rotating, else: :inertial)
       }}
    else
      _ -> {:error, :invalid_covariance}
    end
  end

  defp selector?({:force, i, name}), do: is_integer(i) and i >= 0 and is_atom(name)

  defp selector?({:maneuver, _, name}),
    do: name in [:epoch, :dv_1, :dv_2, :dv_3, :start, :duration, :thrust, :dir_1, :dir_2, :dir_3]

  defp selector?(_), do: false

  defp factor({:factor, g}, n) do
    if Matrix.shape?(g, n, n), do: {:ok, g}, else: {:error, :invalid_factor}
  end

  defp factor({:covariance, p}, n), do: Matrix.psd_factor(p, n)
  defp factor(_, _), do: {:error, :invalid_covariance}

  def matrix(%__MODULE__{factor: g}), do: Matrix.covariance(g)

  @doc "Standard deviation along a Cartesian position gradient."
  def position_sigma(%__MODULE__{factor: [x, y, z | _]}, {a, b, c}) do
    projection = Enum.zip_with([x, y, z], fn [i, j, k] -> a * i + b * j + c * k end)
    :math.sqrt(Matrix.dot(projection, projection))
  end

  @doc "Express the covariance in the chief's local axes at its epoch."
  def to_local(
        %__MODULE__{axes: :cartesian, epoch: epoch, frame: frame} = cov,
        %StateVector{epoch: at, frame: frame} = chief,
        axes,
        kinematics,
        acceleration
      )
      when at == epoch do
    with {:ok, transform} <- LocalOrbitalFrame.prepare(chief, axes, kinematics, acceleration) do
      {:ok, %{apply_transform(cov, transform) | axes: axes, kinematics: kinematics}}
    end
  end

  def to_local(_, _, _, _, _), do: {:error, :covariance_binding}

  def from_local(
        %__MODULE__{axes: axes, epoch: epoch, frame: frame} = cov,
        %StateVector{epoch: at, frame: frame} = chief,
        acceleration
      )
      when axes != :cartesian and at == epoch do
    with {:ok, transform} <- LocalOrbitalFrame.prepare(chief, axes, cov.kinematics, acceleration) do
      {:ok,
       %{
         apply_transform(cov, Prepared.inverse(transform))
         | axes: :cartesian,
           kinematics: :inertial
       }}
    end
  end

  def from_local(_, _, _), do: {:error, :covariance_binding}

  def change_frame(%__MODULE__{axes: :cartesian} = cov, %Frame{} = target, policy) do
    with {:ok, transform} <- FrameTransform.prepare(cov.frame, target, cov.epoch, policy) do
      {:ok,
       %{
         apply_transform(cov, transform)
         | frame: target,
           kinematics:
             if(
               target.orientation in [:itrs, :moon_pa, :moon_me, :iau_moon, :earth_moon_rotating],
               do: :rotating,
               else: :inertial
             )
       }}
    end
  end

  def change_frame(_, _, _), do: {:error, :covariance_binding}

  defp apply_transform(cov, transform) do
    [rx, ry, rz, vx, vy, vz | tail] = cov.factor

    rows =
      Enum.zip_with([rx, ry, rz, vx, vy, vz], fn [x, y, z, u, v, w] ->
        {{a, b, c}, {d, e, f}} = Prepared.rotate(transform, {x, y, z}, {u, v, w})
        [a, b, c, d, e, f]
      end)

    %{cov | factor: Matrix.transpose(rows) ++ tail}
  end
end
