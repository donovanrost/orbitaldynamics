defmodule Orbital.Astro.ForceModels.GravityField.Native do
  @moduledoc "Optional caller-built CPU kernel. Load the library before selecting the native backend."
  @nifs [
    interpolate_tides: 4,
    tide_node: 4,
    tide_node_small: 4,
    acceleration: 5,
    partials: 5,
    acceleration_small: 5,
    partials_small: 5,
    loaded: 0
  ]
  def interpolate_tides(_, _, _, _), do: :erlang.nif_error(:gravity_nif_not_loaded)
  def tide_node(_, _, _, _), do: :erlang.nif_error(:gravity_nif_not_loaded)
  def tide_node_small(_, _, _, _), do: :erlang.nif_error(:gravity_nif_not_loaded)
  def loaded, do: :erlang.nif_error(:gravity_nif_not_loaded)

  def available? do
    loaded()
  rescue
    ErlangError -> false
  end

  def acceleration_small(_, _, _, _, _), do: :erlang.nif_error(:gravity_nif_not_loaded)
  def partials_small(_, _, _, _, _), do: :erlang.nif_error(:gravity_nif_not_loaded)
  def load(path), do: :erlang.load_nif(String.to_charlist(Path.expand(path)), 0)
  def acceleration(_, _, _, _, _), do: :erlang.nif_error(:gravity_nif_not_loaded)
  def partials(_, _, _, _, _), do: :erlang.nif_error(:gravity_nif_not_loaded)

  @doc false
  def pack(kernel) do
    Map.new(Map.delete(kernel, :radius), fn {key, columns} ->
      degree = length(elem(hd(columns), 1)) - 1

      data =
        for {d, rows} <- columns do
          [
            <<d::float-native-64>>
            | Enum.map(rows, fn {a, b, coeffs} ->
                [
                  <<a::float-native-64, b::float-native-64>>
                  | for(x <- Tuple.to_list(coeffs), do: <<x::float-native-64>>)
                ]
              end)
          ]
        end

      {key, {IO.iodata_to_binary(data), degree, length(columns) - 1, kernel.radius * 1.0}}
    end)
  end

  for mode <- [:acceleration, :partials] do
    def unquote(mode)(packed, {x, y, z}) do
      {data, n, m, radius} = Map.fetch!(packed, unquote(mode))
      pos = {x * 1.0, y * 1.0, z * 1.0}

      if n <= 122,
        do: unquote(:"#{mode}_small")(data, n, m, radius, pos),
        else: unquote(mode)(data, n, m, radius, pos)
    rescue
      ArgumentError -> {:error, {:invalid_state, :position_km}}
    end
  end
end
