defmodule Orbital.Ccsds.Ndm.Comprehensive.Layout do
  @moduledoc false
  alias Orbital.Ccsds.{Ndm, Epoch, ParseError}
  alias Orbital.Ccsds.Ndm.Comprehensive.Fields
  def csv(text), do: text |> String.split(",") |> Enum.map(&String.trim/1)
  def ordered(nil, _, _, _, _), do: :ok
  def ordered(_, nil, _, _, _), do: :ok

  def ordered(a, b, m, k, n) when is_binary(a) and is_binary(b) do
    if Ndm.Fields.check_epoch(a, m["TIME_SYSTEM"], n, k) >
         Ndm.Fields.check_epoch(b, m["TIME_SYSTEM"], n, k),
       do: ParseError.fail(:invalid_interval, n, k)
  end

  def ordered(a, b, m, k, n) do
    with {:ok, x} <- relative(a, m),
         {:ok, y} <- relative(b, m),
         true <- x > y,
         do: ParseError.fail(:invalid_interval, n, k)
  end

  defp relative(v, _) when is_number(v), do: {:ok, v}
  defp relative(v, m), do: Epoch.elapsed(v, m["EPOCH_TZERO"], m["TIME_SYSTEM"])

  def parse({key, width, composition}, text, format, n) do
    parts =
      if :binary.match(text, "\t") == :nomatch and :binary.match(text, "\r") == :nomatch and
           :binary.match(text, "\n") == :nomatch,
         do: :binary.split(text, " ", [:global, :trim_all]),
         else: String.split(text)

    unless length(parts) == width + 1, do: ParseError.fail(:invalid_row_width, n, key)
    [time | values] = parts

    tag =
      if :binary.match(time, "T") == :nomatch,
        do: Fields.number(time, format, n, key),
        else: :binary.copy(time)

    data =
      case composition do
        nil ->
          Enum.map(values, &Fields.number(&1, format, n, key))

        {mod, _, cols} ->
          mod.values(cols, values, format, n)
      end

    List.to_tuple([tag | data])
  end

  def check({key, width, composition}, row, scale, last, n) do
    unless is_tuple(row) and tuple_size(row) == width + 1,
      do: ParseError.fail(:invalid_row_width, n, key)

    tag = elem(row, 0)

    order =
      cond do
        is_binary(tag) -> Ndm.Fields.check_epoch(tag, scale, n, key)
        is_number(tag) -> tag
        true -> ParseError.fail(:invalid_epoch, n, key)
      end

    if last != nil do
      if is_tuple(order) != is_tuple(last), do: ParseError.fail(:mixed_time_tags, n, key)
      if order <= last, do: ParseError.fail(:non_increasing_time, n, key)
    end

    if composition do
      {mod, time, cols} = composition
      mod.check_values(time, cols, tag, row, n)
    end

    order
  end
end
