defmodule Orbital.Astro.Environment.TabulatedSun do
  @moduledoc "Geocentric Sun from the verified campaign table, linearly interpolated in Cartesian position."
  alias Orbital.Astro.Environment.{SourceBoundProvider, EphemerisTime}
  alias Orbital.Foundation.Vector3
  defstruct [:samples, :lo, :hi, :identity, axes: :eci_j2000, observer: 399, target: 10]

  def prepare(dataset) do
    with {:ok, descriptor} <- SourceBoundProvider.dataset_descriptor(dataset) do
      samples =
        for s <- dataset.samples,
            do: {EphemerisTime.tdb(s.seconds_since_j2000, :utc), s.sun_position_km}

      {:ok,
       %__MODULE__{
         samples: List.to_tuple(samples),
         lo: elem(hd(samples), 0),
         hi: elem(List.last(samples), 0),
         identity: Orbital.Artifact.Dataset.ref(descriptor)
       }}
    end
  end

  def position(%__MODULE__{lo: lo, hi: hi, samples: samples}, t) when t >= lo and t <= hi do
    bracket(samples, t, 0, tuple_size(samples) - 1)
  end

  def position(_, t), do: {:error, {:outside_ephemeris_coverage, 10, 399, t}}

  defp bracket(samples, t, i, j) when j - i <= 1 do
    {a, x} = elem(samples, i)
    {b, y} = elem(samples, j)

    if a == b,
      do: x,
      else: Vector3.add(x, Vector3.scale(Vector3.subtract(y, x), (t - a) / (b - a)))
  end

  defp bracket(samples, t, i, j) do
    mid = div(i + j, 2)

    if elem(elem(samples, mid), 0) > t,
      do: bracket(samples, t, i, mid),
      else: bracket(samples, t, mid, j)
  end
end
