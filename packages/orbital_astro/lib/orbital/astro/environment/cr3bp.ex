defmodule Orbital.Astro.Environment.CR3BP do
  @moduledoc """
  Circular restricted three-body units and geometric Earth–Moon model.
  Defaults are the JPL periodic-orbit catalogue Earth–Moon system, distinct
  from DE440. At TDB zero the Moon is on ICRF +x and moves toward +y.
  """
  alias Orbital.Foundation.{Frame, StateVector, Vector3}
  alias Orbital.Astro.EarthOrientation
  defstruct mu: 0.01215058560962404, length_km: 389_703.264829278, time_s: 382_981.289129055
  @rot Frame.earth_moon_rotating()

  def to_normalized(sys, %StateVector{frame: @rot} = s) do
    {Vector3.scale(s.position_km, 1 / sys.length_km),
     Vector3.scale(s.velocity_km_s, sys.time_s / sys.length_km)}
  end

  def from_normalized(sys, {r, v}, epoch) do
    StateVector.new!(
      Vector3.scale(r, sys.length_km),
      Vector3.scale(v, sys.length_km / sys.time_s),
      epoch,
      @rot
    )
  end

  def gm(sys, body) when body in [:earth, :moon] do
    mass = if body == :moon, do: sys.mu, else: 1 - sys.mu
    mass * sys.length_km * :math.pow(sys.length_km / sys.time_s, 2)
  end

  defmodule Source do
    @moduledoc false
    defstruct [:identity, :target, :observer, :axes, :lo, :hi, :radius]
    def position(h, t), do: elem(state(h, t), 0)

    def state(h, t) do
      n = 1 / h.identity.time_s
      x = h.radius * :math.cos(n * t)
      y = h.radius * :math.sin(n * t)
      {axes(h, {x, y, 0.0}), axes(h, {-y * n, x * n, 0.0})}
    end

    def acceleration(h, t),
      do: Vector3.scale(position(h, t), -1 / (h.identity.time_s * h.identity.time_s))

    defp axes(%{axes: :icrf}, r), do: r

    defp axes(%{axes: :eci_j2000}, r),
      do: EarthOrientation.position(EarthOrientation.frame_bias(), r, :forward)
  end

  @doc "Circular source for a graph (:icrf) or numerical third body (:eci_j2000)."
  def source(sys, target, observer, axes) when axes in [:icrf, :eci_j2000] do
    {id, x} = coordinate(sys, target)
    {origin, y} = coordinate(sys, observer)

    %Source{
      identity: sys,
      target: id,
      observer: origin,
      axes: axes,
      lo: -1.0e12,
      hi: 1.0e12,
      radius: (x - y) * sys.length_km
    }
  end

  defp coordinate(sys, :earth), do: {399, -sys.mu}
  defp coordinate(sys, :moon), do: {301, 1 - sys.mu}
  defp coordinate(_, :earth_moon_barycenter), do: {3, 0}
end
