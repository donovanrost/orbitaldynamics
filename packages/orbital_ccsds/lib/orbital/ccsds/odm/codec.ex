defmodule Orbital.Ccsds.Odm.Codec do
  @moduledoc false
  alias Orbital.Ccsds.{Opm, Omm, Oem, ParseError}
  alias Orbital.Ccsds.Odm.{Xml, Kvn, Writer}
  @types %{opm: Opm, omm: Omm, oem: Oem}

  def decode(bytes, expected, collection) do
    bytes = String.trim_leading(bytes, "\uFEFF")

    if collection do
      {:ok, Enum.map(Xml.decode(bytes, true), &message/1)}
    else
      {type, _, _} =
        data =
        if String.starts_with?(String.trim_leading(bytes), "<"),
          do: Xml.decode(bytes, false),
          else: Kvn.decode(bytes)

      if expected && expected != type, do: ParseError.fail(:unsupported_message, 1, type)
      {:ok, message(data)}
    end
  rescue
    e in ParseError -> {:error, e}
  end

  defp message({type, header, segments}),
    do: struct!(Map.fetch!(@types, type), header: header, segments: segments)

  def encode(type, msg, opts, iodata?) do
    data = Writer.write(type, msg, opts)
    if iodata?, do: {:ok, data}, else: {:ok, IO.iodata_to_binary(data)}
  rescue
    e in ParseError -> {:error, e}
  end
end
