defmodule Orbital.Ccsds.Ndm.Comprehensive.Fields do
  @moduledoc false
  alias Orbital.Ccsds.{Ndm, Number, ParseError}

  def defaults(table, fields, n) do
    Enum.reduce(table, fields, fn {key, _, _, default}, m ->
      cond do
        Map.has_key?(m, key) or default == :optional -> m
        default == :required -> ParseError.fail(:missing_keyword, n, key)
        true -> Map.put(m, key, default)
      end
    end)
  end

  def parse(spec, kind, key, text, unit, format, n) do
    {type, expected} = spec.spec(kind, key, n)

    # The Blue Book suggests basis labels. Only the schemas restrict them.
    type =
      if format == :kvn and key in ["TRAJ_BASIS", "COV_BASIS", "ATT_BASIS"], do: :text, else: type

    raw = text

    {text, unit} =
      if format == :kvn and type not in [:text] and not is_list(type),
        do: Orbital.Ccsds.Syntax.Kvn.split_unit(text),
        else: {text, unit}

    if format == :kvn and unit != nil and raw != text and :binary.at(raw, byte_size(text)) != 32,
      do: ParseError.fail(:invalid_unit, n, key)

    if unit != nil and unit != expected, do: ParseError.fail(:invalid_unit, n, key)
    if text == "", do: ParseError.fail(:invalid_value, n, key)

    v =
      cond do
        type in [:text, :epoch] or is_list(type) ->
          :binary.copy(text)

        type == :tag and String.contains?(text, "T") ->
          :binary.copy(text)

        type in [:vector, :quaternion, :array] ->
          text |> String.split() |> Enum.map(&number(&1, format, n, key)) |> List.to_tuple()

        type in [:positive_integer, :count, :basis] ->
          case Integer.parse(text) do
            {i, ""} -> i
            _ -> ParseError.fail(:invalid_integer, n, key)
          end

        true ->
          number(text, format, n, key)
      end

    unless valid?(type, v, format), do: ParseError.fail(:invalid_value, n, key)
    v
  end

  # Zero is frequent in sparse covariances, basis vectors and rates.
  def number("0.0", _, _, _), do: 0.0
  def number(text, :kvn, n, k), do: Number.read(text, n, k)
  def number(text, :xml, n, k), do: Number.xml(text, n, k)
  defp valid?(type, v, _) when is_list(type), do: v in type
  defp valid?(:basis, v, _), do: v in [0, 1]
  defp valid?(:quaternion, v, _), do: tuple_size(v) == 4
  defp valid?(:array, v, _), do: tuple_size(v) > 0
  defp valid?(:vector, v, _), do: tuple_size(v) == 3
  defp valid?(:angle, v, :xml), do: v >= -360 and v < 360
  defp valid?(:days, v, :xml), do: v >= 0
  defp valid?(:percent, v, _), do: v >= 0 and v <= 100
  defp valid?(:probability, v, _), do: v >= 0 and v <= 1
  defp valid?(type, v, _) when type in [:positive, :positive_integer], do: v > 0
  defp valid?(type, v, _) when type in [:count, :nonnegative], do: v >= 0
  defp valid?(_, _, _), do: true

  def epochs(spec, kind, fields, scale, n) do
    for {key, type, _, _} <- spec.table(kind), type in [:epoch, :tag], is_binary(fields[key]) do
      Ndm.Fields.check_epoch(
        fields[key],
        if(key == "NEXT_LEAP_EPOCH" or (key == "EPOCH_TZERO" and scale == "SCLK"),
          do: "UTC",
          else: scale
        ),
        n,
        key
      )
    end

    :ok
  end
end
