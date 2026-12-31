defmodule Orbital.Propulsion.Native do
  @moduledoc false
  @on_load :load
  @normal_bytes 4096

  def load do
    :erlang.load_nif(:filename.join(:code.priv_dir(:orbital_propulsion), ~c"propulsion_v1"), 0)
  end

  def combine(rows) do
    data =
      for {_, units, efficiency} <- rows, into: <<>> do
        # Zero is an invalid efficiency. Rust checks cancellation first.
        scale =
          if is_number(efficiency) and efficiency > 0 and efficiency <= 1, do: efficiency, else: 0

        members =
          for unit <- units, into: <<>> do
            pack_unit(unit)
          end

        <<length(units)::64, scale::float, members::binary>>
      end

    if byte_size(data) <= @normal_bytes, do: points(data), else: points_dirty(data)
  end

  defp pack_unit(unit) do
    [x, y, z] = unit["axis"]

    <<:erlang.float(unit["thrust_n"])::float, :erlang.float(unit["isp_s"])::float,
      :erlang.float(x)::float, :erlang.float(y)::float, :erlang.float(z)::float>>
  rescue
    # An invalid unit keeps conversion errors in mode order.
    ArgumentError -> <<0::320>>
  end

  def load_tank(tank, dry, loaded, rows) do
    max_load = convert(tank["max_load_kg"], :arithmetic)
    dry = convert(dry, :dry_overflow)
    loaded = convert(loaded, :arithmetic)

    data =
      for row <- rows, into: <<>> do
        basis = if row["basis"] == "kg", do: 0, else: 1
        <<basis, convert(row["value"], :insufficient)::float>>
      end

    geometry =
      case tank do
        %{"volume_m3" => v, "density_kg_m3" => d} ->
          {convert(v, :arithmetic), convert(d, :arithmetic)}

        _ ->
          nil
      end

    inputs = {max_load, dry, loaded, geometry}

    if byte_size(data) <= @normal_bytes,
      do: allocate(inputs, data),
      else: allocate_dirty(inputs, data)
  catch
    {:overflow, reason} -> {:error, reason}
  end

  defp convert(value, reason) do
    :erlang.float(value)
  rescue
    ArgumentError -> throw({:overflow, reason})
  end

  def gravity, do: :erlang.nif_error(:not_loaded)
  def points(_), do: :erlang.nif_error(:not_loaded)
  def points_dirty(_), do: :erlang.nif_error(:not_loaded)
  def allocate(_, _), do: :erlang.nif_error(:not_loaded)
  def allocate_dirty(_, _), do: :erlang.nif_error(:not_loaded)
end
