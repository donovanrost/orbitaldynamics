defmodule Orbital.Radiation.Spectrum do
  @moduledoc """
  Row-major little-endian float64 omnidirectional spectra. Rows are positions,
  columns are energies in MeV. Integral flux is in cm⁻² s⁻¹ and differential
  flux in cm⁻² s⁻¹ MeV⁻¹. Indices are zero-based. Missing cells contribute
  zero, with separate coverage for integral and differential flux.
  """
  import Bitwise

  @enforce_keys [
    :integral,
    :differential,
    :flags,
    :spatial,
    :coordinates,
    :energies_mev,
    :provenance
  ]
  defstruct @enforce_keys ++ [epochs: nil]
  def size(s), do: byte_size(s.spatial)

  def spatial_status(s, i),
    do: elem({:valid, :outside_l_range, :trace_failed}, :binary.at(s.spatial, i))

  def coordinates(s, i) do
    <<x::little-float, y::little-float, z::little-float, b::little-float, min::little-float,
      l::little-float, ratio::little-float>> = binary_part(s.coordinates, i * 56, 56)

    %{
      vector_nt: {x, y, z},
      b_nt: b,
      b_min_nt: min,
      l: l,
      b_over_b0: ratio,
      status: spatial_status(s, i)
    }
  end

  def cell(s, i, j) do
    n = length(s.energies_mev)
    unless j in 0..(n - 1)//1, do: raise(ArgumentError, "invalid energy index")
    k = i * n + j
    f = :binary.at(s.flags, k)
    status = spatial_status(s, i)

    %{
      integral: value(s.integral, k),
      differential: value(s.differential, k),
      integral_status: coverage(status, f, 1, :below_map),
      differential_status: coverage(status, f, 2, :missing_endpoint),
      clipped: (f &&& 4) != 0,
      nonmonotonic: (f &&& 8) != 0
    }
  end

  defp coverage(:valid, f, mask, reason), do: if((f &&& mask) == 0, do: :valid, else: reason)
  defp coverage(status, _, _, _), do: status

  defp value(data, i) do
    <<x::little-float>> = binary_part(data, i * 8, 8)
    x
  end

  @doc "Integrate the entire sampled interval, including both endpoints, by nonuniform trapezoids."
  def fluence(%{epochs: [_, _ | _] = epochs} = s) do
    times = Enum.map(epochs, &Orbital.Foundation.Epoch.to_seconds/1)
    duration = List.last(times) - hd(times)

    weights =
      Enum.zip_with([hd(times) | times], tl(times) ++ [List.last(times)], fn a, b ->
        (b - a) / 2
      end)

    n = length(s.energies_mev)
    rows = Enum.with_index(weights)

    bins =
      Enum.with_index(s.energies_mev, fn e, j ->
        {a, d, ca, cd} =
          Enum.reduce(rows, {0.0, 0.0, %{}, %{}}, fn {w, i}, {a, d, ca, cd} ->
            k = i * n + j
            f = :binary.at(s.flags, k)
            status = spatial_status(s, i)
            ia = coverage(status, f, 1, :below_map)
            id = coverage(status, f, 2, :missing_endpoint)

            {a + w * value(s.integral, k), d + w * value(s.differential, k),
             Map.update(ca, ia, w, &(&1 + w)), Map.update(cd, id, w, &(&1 + w))}
          end)

        %{
          energy_mev: e,
          integral_fluence: a,
          differential_fluence: d,
          mean_integral: a / duration,
          mean_differential: d / duration,
          integral_seconds: ca,
          differential_seconds: cd
        }
      end)

    %{
      starts_at: hd(epochs),
      ends_at: List.last(epochs),
      duration_s: duration,
      quadrature: :trapezoidal,
      bins: bins,
      provenance: s.provenance
    }
  end
end
