defmodule Orbital.Ccsds.Adm.Kvn do
  @moduledoc false
  alias Orbital.Ccsds.{Adm.Block, Adm.Builder, ParseError, Syntax.Kvn}

  def decode(bytes, type) do
    {{b, pending}, line} = Kvn.reduce_ascii(bytes, {type, []}, &token/3)
    if !is_struct(b, Builder) or pending != [], do: ParseError.fail(:unexpected_end, line, "ADM")
    b = if type == :apm, do: b |> close_implicit(line) |> Builder.close_data(line), else: b
    Builder.finish(b, line)
  end

  defp token(token, {type, []}, line) when is_atom(type) do
    key = "CCSDS_#{String.upcase(to_string(type))}_VERS"

    case token do
      {:field, ^key, v} -> {Builder.new(type, v, line), []}
      _ -> ParseError.fail(:unsupported_message, line, key)
    end
  end

  defp token({:comment, v}, {%{type: :apm} = b, pending}, line),
    do: {b, [{String.trim(v), line} | pending]}

  defp token({:comment, v}, {b, []}, line), do: {Builder.comment(b, String.trim(v), line), []}

  defp token({:raw, text}, {%{type: :aem} = b, []}, line) do
    b =
      case text do
        "META_START" ->
          Builder.metadata(b, line)

        "META_STOP" ->
          Builder.close_meta(b, line)

        "DATA_START" ->
          Builder.data(b, line)

        "DATA_STOP" ->
          Builder.close_data(b, line)

        _ when b.section == :data ->
          [epoch | values] = :binary.split(text, " ", [:global, :trim_all])
          Builder.row(b, epoch, values, line)

        _ ->
          ParseError.fail(:unexpected_block, line, text)
      end

    {b, []}
  end

  defp token({:raw, text}, {%{type: :apm, version: "2.0"} = b, pending}, line) do
    b = comments(b, pending)

    case String.split(text, "_") do
      [type, "START"] when b.segment.epoch != nil -> {Builder.open(b, type, line), []}
      [type, "STOP"] -> {Builder.close_block(b, type, line), []}
      _ -> ParseError.fail(:unexpected_block, line, text)
    end
  end

  defp token({:field, key, v}, {%{type: :apm} = b, pending}, line) do
    b =
      cond do
        key == "OBJECT_NAME" and b.section == :header ->
          Builder.metadata(b, line)

        key == "EPOCH" and b.section == :metadata ->
          b |> Builder.close_meta(line) |> Builder.data(line)

        b.section == :data and b.version == "1.0" and key != "EPOCH" ->
          type = Block.legacy_type(key)

          if type && (b.block == nil or b.block.type != type or key == "MAN_EPOCH_START"),
            do: b |> close_implicit(line) |> Builder.open(type, line),
            else: b

        true ->
          b
      end

    b = comments(b, pending)

    b =
      cond do
        b.section in [:header, :metadata] ->
          Builder.field(b, key, v, line)

        key == "EPOCH" ->
          Builder.epoch(b, v, line)

        true ->
          {text, unit} = Kvn.split_unit(v)

          if unit && !String.starts_with?(v, text <> " "),
            do: ParseError.fail(:invalid_unit, line, key)

          Builder.member(b, key, text, unit, line)
      end

    {b, []}
  end

  defp token({:field, k, v}, {%{section: section} = b, []}, line)
       when section in [:header, :metadata], do: {Builder.field(b, k, v, line), []}

  defp token(_, _, line), do: ParseError.fail(:unexpected_keyword, line, "ADM")

  defp comments(b, pending),
    do: Enum.reduce(Enum.reverse(pending), b, fn {v, l}, acc -> Builder.comment(acc, v, l) end)

  defp close_implicit(%{version: "1.0", block: %Block{type: type}} = b, line),
    do: Builder.close_block(b, type, line)

  defp close_implicit(b, _), do: b
end
