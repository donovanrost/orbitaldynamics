defmodule Orbital.Astro.EarthOrientation.CIPTable do
  @moduledoc """
  Immutable six-point Lagrange table of nominal CIP X, Y, CIO locator s and equation of the origins.
  Times are TT seconds since J2000. Private support knots cover both endpoints.
  """
  alias Orbital.Astro.EarthOrientation.{Matrix, Model}
  @enforce_keys [:first_tt_s, :last_tt_s, :step_s, :samples]
  defstruct @enforce_keys ++ [origins: nil]

  @doc "Samples a closed TT interval at one-hour or four-hour spacing."
  def build(first, last, step \\ 14400)

  def build(first, last, step)
      when is_number(first) and is_number(last) and first <= last and step in [3600, 14400] do
    knots = for i <- -2..(floor((last - first) / step) + 3), do: Model.xys_eo(first + i * step)
    {samples, origins} = Enum.unzip(knots)

    {:ok,
     %__MODULE__{
       first_tt_s: first,
       last_tt_s: last,
       step_s: step,
       samples: List.to_tuple(samples),
       origins: List.to_tuple(origins)
     }}
  rescue
    ArithmeticError -> {:error, :invalid_tt_span}
  end

  def build(_, _, _), do: {:error, :invalid_tt_span}

  # Keep timeline.rs in sync. IlluminationBatchTest checks packed states byte for byte.
  def lookup(%__MODULE__{first_tt_s: first, last_tt_s: last, step_s: h, samples: samples}, tt)
      when is_number(tt) and tt >= first and tt <= last do
    {k, weights} = stencil(tt, first, h)
    {:ok, weighted(samples, k, weights, {0.0, 0.0, 0.0})}
  end

  def lookup(%__MODULE__{}, _), do: {:error, {:unsupported_time, :outside_cip_table}}

  @doc "Nominal GCRF to TOD matrix at TT seconds since J2000."
  def tod(%__MODULE__{origins: nil, first_tt_s: first, last_tt_s: last}, tt)
      when is_number(tt) and tt >= first and tt <= last,
      do: {:ok, Model.pnm06a(Model.centuries(tt))}

  def tod(%__MODULE__{first_tt_s: first, last_tt_s: last} = table, tt)
      when is_number(tt) and tt >= first and tt <= last do
    {k, weights} = stencil(tt, first, table.step_s)
    {x, y, s} = weighted(table.samples, k, weights, {0.0, 0.0, 0.0})

    eo =
      weights
      |> Enum.with_index(k)
      |> Enum.reduce(0.0, fn {w, i}, sum -> sum + w * elem(table.origins, i) end)

    {:ok, Matrix.multiply(Matrix.rz(eo), Model.celestial(x, y, s))}
  end

  def tod(%__MODULE__{}, _), do: {:error, {:unsupported_time, :outside_cip_table}}

  defp stencil(tt, first, h) do
    u = (tt - first) / h
    k = floor(u)
    f = u - k
    # Six cardinal basis polynomials at knots -2,-1,0,1,2,3.
    weights = [
      -(f + 1) * f * (f - 1) * (f - 2) * (f - 3) / 120,
      (f + 2) * f * (f - 1) * (f - 2) * (f - 3) / 24,
      -(f + 2) * (f + 1) * (f - 1) * (f - 2) * (f - 3) / 12,
      (f + 2) * (f + 1) * f * (f - 2) * (f - 3) / 12,
      -(f + 2) * (f + 1) * f * (f - 1) * (f - 3) / 24,
      (f + 2) * (f + 1) * f * (f - 1) * (f - 2) / 120
    ]

    {k, weights}
  end

  defp weighted(_, _, [], sum), do: sum

  defp weighted(samples, k, [w | rest], {x, y, s}) do
    {a, b, c} = elem(samples, k)
    weighted(samples, k + 1, rest, {x + w * a, y + w * b, s + w * c})
  end
end
