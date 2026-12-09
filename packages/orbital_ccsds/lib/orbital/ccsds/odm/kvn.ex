defmodule Orbital.Ccsds.Odm.Kvn do
  @moduledoc false
  alias Orbital.Ccsds.Odm.Builder
  alias Orbital.Ccsds.ParseError

  def decode(bytes) do
    case Orbital.Ccsds.Syntax.Kvn.reduce(bytes, nil, &consume/3) do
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
