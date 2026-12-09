defmodule Orbital.Ccsds.Tdm.Kvn do
  @moduledoc false
  alias Orbital.Ccsds.{ParseError, Tdm.Builder}

  def decode(bytes) do
    bytes =
      if :binary.match(bytes, "\r") == :nomatch,
        do: bytes,
        else: Regex.replace(~r/\r\n|\n\r|\r/, bytes, "\n")

    {builder, line} = Orbital.Ccsds.Syntax.Kvn.reduce(bytes, nil, &consume/3, 254)
    Builder.finish(builder, line)
  end

  defp consume({:field, "CCSDS_TDM_VERS", value}, nil, line), do: Builder.new(:tdm, value, line)
  defp consume(_, nil, line), do: ParseError.fail(:unsupported_message, line, "CCSDS_TDM_VERS")
  defp consume({:comment, text}, builder, line), do: Builder.comment(builder, text, line)
  defp consume({:raw, "META_START"}, builder, line), do: Builder.metadata(builder, line)
  defp consume({:raw, "META_STOP"}, builder, line), do: Builder.close_meta(builder, line)
  defp consume({:raw, "DATA_START"}, builder, line), do: Builder.data(builder, line)
  defp consume({:raw, "DATA_STOP"}, builder, line), do: Builder.close_data(builder, line)
  defp consume({:raw, key}, _, line), do: ParseError.fail(:unexpected_block, line, key)

  defp consume({:field, key, value}, %{mode: :data} = builder, line) do
    case :binary.split(value, " ") do
      [epoch, number] ->
        Builder.record(builder, key, epoch, String.trim_leading(number), :kvn, line)

      _ ->
        ParseError.fail(:invalid_observation, line, key)
    end
  end

  defp consume({:field, key, value}, builder, line), do: Builder.field(builder, key, value, line)
end
