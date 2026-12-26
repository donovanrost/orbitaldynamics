defmodule Orbital.Astro.ForceModels.GravityField.Admittance do
  @moduledoc "Minor-wave weights for ocean potential coefficients."
  alias Orbital.Astro.Tides.{Arguments, Phases}

  @external_resource Path.expand(
                       "../../../../../priv/earth_orientation/gravity_admittance.txt",
                       __DIR__
                     )
  @table (for line <- File.stream!(@external_resource), into: %{} do
            [id, h | pivots] = String.split(line)

            {Phases.multipliers(id),
             {String.to_float(h), Enum.map(pivots, &Phases.multipliers/1)}}
          end)
  @digest :crypto.hash(:sha256, File.read!(@external_resource)) |> Base.encode16(case: :lower)
  defstruct [:majors, :weights, :description]

  @doc "Read a whitespace matrix, one major per row. Both axes are ordered Doodson strings."
  def parse(bytes, majors, waves) do
    rows = ids(majors, :majors)
    cols = ids(waves, :waves)
    lines = String.split(bytes, "\n", trim: true)
    if length(lines) != length(rows), do: fail(length(lines) + 1, :majors, :dimension)

    matrix =
      for {line, i} <- Enum.with_index(lines, 1) do
        values = String.split(line)
        if length(values) != length(cols), do: fail(i, :waves, :dimension)

        for value <- values do
          case Float.parse(value) do
            {x, ""} -> x
            _ -> fail(i, :weight, :invalid_number)
          end
        end
      end

    weights =
      Enum.zip_with([cols | matrix], fn [id | values] ->
        sparse = for {v, j} <- Enum.with_index(values), v != 0, do: {j, v}
        {id, sparse}
      end)

    for {id, j} <- Enum.with_index(rows) do
      unless List.keyfind(weights, id, 0) == {id, [{j, 1.0}]},
        do: fail(j + 1, :majors, :missing_identity)
    end

    hash =
      :crypto.hash(:sha256, :erlang.term_to_binary({rows, cols, bytes}))
      |> Base.encode16(case: :lower)

    {:ok,
     %__MODULE__{majors: rows, weights: weights, description: %{model: :matrix, sha256: hash}}}
  catch
    {:error, _} = error -> error
  end

  defp ids(list, field) do
    unless is_list(list) and list != [], do: fail(1, field, :empty)
    ids = Enum.map(list, &Phases.multipliers/1)
    if nil in ids or Enum.uniq(ids) != ids, do: fail(1, field, :invalid_doodson)
    ids
  end

  defp fail(line, field, reason), do: throw({:error, %{line: line, field: field, reason: reason}})

  @doc false
  def prepare(%__MODULE__{majors: rows} = a, rows), do: {a.weights, a.description}
  def prepare(%__MODULE__{}, _), do: fail(1, :majors, :wave_order)

  def prepare(mode, rows) when mode in [:none, :iers] do
    indices = Map.new(Enum.with_index(rows))
    main = for {k, i} <- Enum.with_index(rows), do: {k, [{i, 1.0}]}

    if mode == :none do
      {main, %{model: :none}}
    else
      rates = Arguments.at(:conventional, 0, 0).rates

      minor =
        for {id, {h, [a, b]}} <- Enum.sort(@table),
            not Map.has_key?(indices, id),
            Map.has_key?(indices, a),
            Map.has_key?(indices, b) do
          f = Arguments.angle(id, rates)
          u = Arguments.angle(a, rates)
          v = Arguments.angle(b, rates)

          {id,
           [
             {indices[a], h / elem(@table[a], 0) * (v - f) / (v - u)},
             {indices[b], h / elem(@table[b], 0) * (f - u) / (v - u)}
           ]}
        end

      {main ++ minor, %{model: :iers_6_7, sha256: @digest}}
    end
  end

  def prepare(_, _), do: fail(1, :admittance, :invalid)

  @doc false
  def factors(weights, count, %{doodson: angles, rates: rates}) do
    Enum.reduce(weights, :erlang.make_tuple(count, {0.0, 0.0}), fn {id, row}, acc ->
      {c, s, _, _} = Phases.at(id, 0.0, angles, rates)

      Enum.reduce(row, acc, fn {i, w}, a ->
        {x, y} = elem(a, i)
        put_elem(a, i, {x + w * c, y + w * s})
      end)
    end)
  end
end
