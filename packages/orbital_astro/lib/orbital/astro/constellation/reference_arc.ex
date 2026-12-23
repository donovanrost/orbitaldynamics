defmodule Orbital.Astro.Constellation.ReferenceArc do
  @moduledoc "Big-endian ten-second J2 state knots and member rotations for native studies."
  alias Orbital.Astro.{Constellation.ShellOrbit, Propagators.J2}
  alias Orbital.Foundation.CentralBody

  def member(data, node, phase) do
    {delay, angle} = ShellOrbit.offset(data, node, phase)
    pack([delay, :math.cos(angle), :math.sin(angle)])
  end

  defp pack(xs), do: for(x <- xs, into: <<>>, do: <<x::float>>)

  def arc(seed, span) do
    body = CentralBody.earth()

    {rows, _} =
      Enum.map_reduce(0..(ceil(span / 10) + 1), seed, fn _, state ->
        {:ok, next} = J2.coast(state, body, 10, 10)
        {pack(Tuple.to_list(state.position_km) ++ Tuple.to_list(state.velocity_km_s)), next}
      end)

    IO.iodata_to_binary(rows)
  end
end
