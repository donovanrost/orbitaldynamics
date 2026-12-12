defmodule Orbital.Astro.Environment.BodyFrame do
  @moduledoc false
  alias Orbital.Astro.EarthOrientation.{Matrix, Timeline}
  alias Orbital.Foundation.{Epoch, Frame}

  def prepare({:iers, %Timeline{} = timeline}, epoch),
    do: {:ok, {:iers, timeline, epoch}, %{iers: Timeline.describe(timeline)}}

  def prepare({:uniform_rotation, %Epoch{scale: scale} = epoch, theta, omega} = spec, %Epoch{
        scale: scale
      })
      when is_number(theta) and is_number(omega),
      do: {:ok, {:uniform_rotation, epoch.seconds_since_j2000, theta, omega}, spec}

  def prepare(_, _), do: {:error, :invalid_body_frame}

  def at(slot, _, stage) when is_integer(slot), do: {:ok, elem(stage, slot)}

  def at({:iers, timeline, epoch}, t, _) do
    with {:ok, r} <-
           Timeline.rotation_at(
             timeline,
             %{epoch | seconds_since_j2000: t},
             Frame.earth_inertial_j2000()
           ),
         do: {:ok, {Matrix.multiply(r.from_tirs, r.to_tirs), r.to_tirs, r.from_tirs, 7.292115e-5}}
  end

  def at({:uniform_rotation, origin, theta, omega}, t, _) do
    m = Matrix.rz(theta + (t - origin) * omega)
    {:ok, {m, m, {{1, 0, 0}, {0, 1, 0}, {0, 0, 1}}, omega}}
  end
end
