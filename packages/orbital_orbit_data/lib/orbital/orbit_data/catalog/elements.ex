defmodule Orbital.OrbitData.Catalog.Elements do
  @moduledoc """
  Packed mean elements in snapshot order. Layout 1 uses 96-byte little-endian
  rows. UTC seconds and femtoseconds (signed i64 each) precede nine f64s in
  published units (inclination, RAAN, eccentricity, argument of perigee, mean
  anomaly, mean motion, B*, first and second Taylor coefficients). The tail
  is catalog number (u32), ephemeris type (u8), kind (u8, 1 for GP, 0 for
  Cartesian, 2 for OEM), and flags (u16, low nine bits restore integers, bits 9 and 10
  indicate absent derivatives, bit 11 marks an unrepresentable SGP4 input).
  Unrepresentable fields use zero placeholders and exact sparse overrides.
  """
  import Bitwise
  alias Orbital.Foundation.Epoch
  alias Orbital.OrbitData.Sgp4Elements
  defstruct version: 1, data: <<>>, ephemerides: %{}

  @doc "Share the selected packed rows and rebase their OEM indices to zero before sending to a worker."
  def slice(%__MODULE__{data: data, ephemerides: table} = view, first..last//1 = rows)
      when first >= 0 and first <= last and last < div(byte_size(data), 96) do
    selected =
      if map_size(table) == 0,
        do: %{},
        else: for(i <- rows, e = table[i], into: %{}, do: {i - first, e})

    %{view | data: binary_part(data, 96 * first, 96 * (last - first + 1)), ephemerides: selected}
  end

  @doc "Gather strictly increasing snapshot rows and rebase sparse ephemerides."
  def select(%__MODULE__{} = block, rows) when is_list(rows) do
    {data, table, _, _} =
      Enum.reduce(rows, {<<>>, %{}, -1, 0}, fn i, {data, table, prev, j} ->
        unless is_integer(i) and i > prev and i < div(byte_size(block.data), 96),
          do: raise(ArgumentError, "expected increasing catalog rows in range")

        row = binary_part(block.data, i * 96, 96)

        table =
          case block.ephemerides[i] do
            nil -> table
            e -> Map.put(table, j, e)
          end

        {<<data::binary, row::binary>>, table, i, j + 1}
      end)

    %{block | data: data, ephemerides: table}
  end

  @fields ~w(inclination_deg raan_deg eccentricity argument_of_perigee_deg mean_anomaly_deg mean_motion_rev_per_day bstar mean_motion_dot_over_2 mean_motion_ddot_over_6)a

  @doc false
  def append(data, {:ephemeris, _}), do: {<<data::binary, 0::744, 2, 0::16>>, %{}}
  def append(data, {:state, _}), do: {<<data::binary, 0::768>>, %{}}

  def append(data, {:sgp4, e}) do
    flags =
      if(e.mean_motion_dot_over_2 == nil, do: 512, else: 0) +
        if e.mean_motion_ddot_over_6 == nil, do: 1024, else: 0

    {flags, overflow, _} =
      Enum.reduce(@fields, {flags, %{}, 1}, fn field, {flags, extra, bit} ->
        value = Map.fetch!(e, field)

        cond do
          is_integer(value) and abs(value) > 9_007_199_254_740_992 ->
            {flags, Map.put(extra, field, value), bit * 2}

          is_integer(value) ->
            {flags ||| bit, extra, bit * 2}

          true ->
            {flags, extra, bit * 2}
        end
      end)

    {e, flags} =
      if map_size(overflow) == 0,
        do: {e, flags},
        else: Enum.reduce(overflow, {e, flags}, &project/2)

    {pack(data, e, flags), overflow}
  end

  # Integer metadata is preserved by Store. Only the first seven numeric
  # slots participate in SGP4 initialization, which ignores both derivatives.
  defp project({field, value}, {e, flags}) do
    {Map.put(e, field, value * 1.0), flags}
  rescue
    ArithmeticError ->
      invalid = if field in [:mean_motion_dot_over_2, :mean_motion_ddot_over_6], do: 0, else: 2048
      {Map.put(e, field, 0.0), flags ||| invalid}
  end

  defp pack(data, e, flags) do
    <<data::binary, e.epoch.seconds::little-signed-64, e.epoch.femtoseconds::little-signed-64,
      e.inclination_deg::little-float-64, e.raan_deg::little-float-64,
      e.eccentricity::little-float-64, e.argument_of_perigee_deg::little-float-64,
      e.mean_anomaly_deg::little-float-64, e.mean_motion_rev_per_day::little-float-64,
      e.bstar::little-float-64, e.mean_motion_dot_over_2 || 0::little-float-64,
      e.mean_motion_ddot_over_6 || 0::little-float-64, e.catalog_number::little-32,
      e.ephemeris_type, 1, flags::little-16>>
  end

  # Compile the same layout for public typed reads and scalar export.
  defmacrop restore(:read, seconds, fraction, fields) do
    epoch =
      quote do: %Epoch{scale: :utc, seconds: unquote(seconds), femtoseconds: unquote(fraction)}

    quote do: %Sgp4Elements{unquote_splicing([epoch: epoch] ++ fields)}
  end

  defmacrop restore(:unpack, seconds, fraction, fields) do
    quote do: {%{unquote_splicing(fields)}, unquote(seconds), unquote(fraction)}
  end

  for mode <- [:read, :unpack] do
    @doc false
    def unquote(mode)(data, row, name, designator, classification, set, rev) do
      offset = row * 96

      <<_::binary-size(^offset), s::little-signed-64, fs::little-signed-64, i::little-float-64,
        node::little-float-64, e::little-float-64, arg::little-float-64, m::little-float-64,
        n::little-float-64, b::little-float-64, d::little-float-64, dd::little-float-64,
        cat::little-32, type, 1, flags::little-16, _::binary>> = data

      restore(unquote(mode), s, fs,
        object_name: name,
        international_designator: designator,
        classification: classification,
        element_set_number: set,
        revolution_number: rev,
        catalog_number: cat,
        ephemeris_type: type,
        inclination_deg: value(i, flags, 1),
        raan_deg: value(node, flags, 2),
        eccentricity: value(e, flags, 4),
        argument_of_perigee_deg: value(arg, flags, 8),
        mean_anomaly_deg: value(m, flags, 16),
        mean_motion_rev_per_day: value(n, flags, 32),
        bstar: value(b, flags, 64),
        mean_motion_dot_over_2: if((flags &&& 512) == 0, do: value(d, flags, 128)),
        mean_motion_ddot_over_6: if((flags &&& 1024) == 0, do: value(dd, flags, 256))
      )
    end
  end

  @compile {:inline, value: 3}
  defp value(x, flags, bit) when (flags &&& bit) != 0, do: trunc(x)
  defp value(x, _, _), do: x
end
