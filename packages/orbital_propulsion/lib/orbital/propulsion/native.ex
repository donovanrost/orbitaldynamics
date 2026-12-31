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
            [x, y, z] = unit["axis"]

            <<word(unit["thrust_n"])::float, word(unit["isp_s"])::float, float(x)::float,
              float(y)::float, float(z)::float>>
          end

        <<length(units)::64, scale::float, members::binary>>
      end

    if byte_size(data) <= @normal_bytes, do: points(data), else: points_dirty(data)
  end

  def load_tank(tank, dry, loaded, rows) do
    geometry =
      case tank do
        %{"volume_m3" => v, "density_kg_m3" => d} -> {float(v), float(d)}
        _ -> nil
      end

    inputs = {float(tank["max_load_kg"]), float(dry), float(loaded), geometry}

    data =
      for row <- rows, into: <<>> do
        basis = if row["basis"] == "kg", do: 0, else: 1
        <<basis, float(row["value"])::float>>
      end

    if byte_size(data) <= @normal_bytes,
      do: allocate(inputs, data),
      else: allocate_dirty(inputs, data)
  catch
    :overflow -> {:error, :insufficient}
  end

  # Zero fails Unit::checked in batch order, even if a later rating
  # cannot be represented in binary64.
  defp word(value) do
    float(value)
  catch
    :overflow -> 0.0
  end

  defp float(value) do
    :erlang.float(value)
  rescue
    ArgumentError -> throw(:overflow)
  end

  def gravity, do: :erlang.nif_error(:not_loaded)
  def points(_), do: :erlang.nif_error(:not_loaded)
  def points_dirty(_), do: :erlang.nif_error(:not_loaded)
  def allocate(_, _), do: :erlang.nif_error(:not_loaded)
  def allocate_dirty(_, _), do: :erlang.nif_error(:not_loaded)
end
