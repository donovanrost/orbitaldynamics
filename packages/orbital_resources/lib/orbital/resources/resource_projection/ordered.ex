defmodule Orbital.Resources.ResourceProjection.Ordered do
  @moduledoc false
  alias Orbital.Resources.Native

  def project({s, cap, _, _, _}, []) do
    {[], if(is_number(s) and is_number(cap), do: max(0.0, s - cap))}
  end

  def project({s, _, _, b, _} = initial, steps) do
    input =
      for step <- steps, into: <<>> do
        <<step.produced::float-native, step.offered::float-native, step.delta::float-native>>
      end

    {output, total, failed_index} =
      if byte_size(input) <= 256 * 24 do
        Native.project(initial, input)
      else
        Native.project_dirty(initial, input)
      end

    # A failed batch includes only the rows preceding the failed index.
    # Render those first so a prior evidence error wins, then raise.
    {unpack(output, s, 0.0, b, []), if(is_nil(failed_index), do: total, else: :badarith)}
  end

  # Before-values come from the preceding output, including an overfull initial store.
  defp unpack(<<>>, _, _, _, rows), do: Enum.reverse(rows)

  defp unpack(
         <<fill::float-native, available::float-native, sent::float-native, loss::float-native,
           unused::float-native, delta::float-native, margin::float-native, demand::float-native,
           link::float-native, shortfall::float-native, energy::float-native,
           charge::float-native, overuse::float-native, rest::binary>>,
         s,
         d,
         b,
         rows
       ) do
    fill = optional(fill)
    energy = optional(energy)

    row =
      {s, fill, optional(available), sent, optional(loss), unused, delta, optional(margin), d,
       demand, optional(link), optional(shortfall), b, energy, optional(charge),
       optional(overuse)}

    unpack(rest, fill, demand, energy, [row | rows])
  end

  # Optional columns are nonnegative. Signed changes never use this sentinel.
  defp optional(-1.0), do: nil
  defp optional(x), do: x
end
