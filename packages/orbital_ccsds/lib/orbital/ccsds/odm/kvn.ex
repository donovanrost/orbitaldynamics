defmodule Orbital.Ccsds.Odm.Kvn do
  @moduledoc false
  alias Orbital.Ccsds.Odm.Builder
  alias Orbital.Ccsds.ParseError

  def reduce(bytes, profile, acc, fun) do
    {{current, rows}, line} =
      Orbital.Ccsds.Syntax.Kvn.reduce(bytes, {nil, acc}, fn
        {:field, "CCSDS_OMM_VERS", v}, {current, rows}, n ->
          rows = if current, do: fun.(complete(current, n - 1), rows), else: rows
          {begin_record(v, n, profile), rows}

        {:comment, _}, {nil, _} = acc, _ ->
          acc

        _, {nil, _}, n ->
          ParseError.fail(:unsupported_message, n, "header")

        _, {{:error, _}, _} = acc, _ ->
          acc

        token, {s, rows}, n ->
          {read_token(token, s, n), rows}
      end)

    if is_nil(current), do: ParseError.fail(:unsupported_message, line, "header")
    fun.(complete(current, line), rows)
  end

  defp begin_record(v, line, p) do
    %{Builder.new(:omm, v, line) | profile: p}
  rescue
    e in ParseError -> {:error, e}
  end

  defp read_token(token, s, n) do
    consume(token, s, n)
  rescue
    e in ParseError -> {:error, e}
  end

  defp complete({:error, _} = error, _), do: error

  defp complete(s, line) do
    Builder.finish(%{s | pending: []}, line)
  rescue
    e in ParseError -> {:error, e}
  end

  def decode(bytes, profile) do
    case Orbital.Ccsds.Syntax.Kvn.reduce(bytes, nil, fn token, state, n ->
           case consume(token, state, n) do
             %{type: :omm} = s when is_nil(state) -> %{s | profile: profile}
             s -> s
           end
         end) do
      {nil, line} -> ParseError.fail(:unsupported_message, line, "header")
      {s, line} -> Builder.finish(s, line)
    end
  end

  defp consume({:field, key, v}, nil, line) do
    type =
      case key do
        "CCSDS_OPM_VERS" -> :opm
        "CCSDS_OMM_VERS" -> :omm
        "CCSDS_OEM_VERS" -> :oem
        _ -> ParseError.fail(:unsupported_message, line, key)
      end

    Builder.new(type, v, line)
  end

  defp consume(_, nil, line), do: ParseError.fail(:unsupported_message, line, "header")
  defp consume({:comment, text}, s, _), do: Builder.comment(s, text)
  defp consume({:raw, "META_START"}, s, line), do: Builder.start_meta(s, line)
  defp consume({:raw, "META_STOP"}, s, line), do: Builder.stop_meta(s, line)
  defp consume({:raw, "COVARIANCE_START"}, s, line), do: Builder.start_cov(s, line)
  defp consume({:raw, "COVARIANCE_STOP"}, s, line), do: Builder.stop_cov(s, line)
  defp consume({:raw, row}, s, line), do: Builder.raw(s, row, line)

  defp consume({:field, key, value}, s, line) do
    if s.mode == :cov and key not in ["EPOCH", "COV_REF_FRAME"],
      do: ParseError.fail(:unexpected_block, line, key)

    {v, unit} =
      if Orbital.Ccsds.Odm.Fields.unit(key),
        do: Orbital.Ccsds.Syntax.Kvn.split_unit(value),
        else: {value, nil}

    Builder.put(s, key, v, unit, line)
  end
end
