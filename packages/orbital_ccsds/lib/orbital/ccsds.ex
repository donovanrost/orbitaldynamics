defmodule Orbital.Ccsds do
  @moduledoc "Reads orbit and tracking data messages in KVN or XML, including XML NDM collections."
  alias Orbital.Ccsds.{Odm, Tdm, ParseError, Ndm}
  @models %{opm: Orbital.Ccsds.Opm, omm: Orbital.Ccsds.Omm, oem: Orbital.Ccsds.Oem, tdm: Tdm}
  def decode(bytes, opts \\ []) do
    bytes = String.trim_leading(bytes, "\uFEFF")
    input = String.trim_leading(bytes)

    cond do
      String.starts_with?(input, "<") -> xml(bytes, false)
      String.starts_with?(input, "CCSDS_TDM_VERS") -> Tdm.decode(bytes, opts)
      true -> Odm.Codec.decode(bytes, nil, false)
    end
  end

  def decode_ndm(bytes, _opts \\ []), do: xml(String.trim_leading(bytes, "\uFEFF"), true)

  defp xml(bytes, collection) do
    families = Map.put(Odm.Xml.families(), "tdm", {:tdm, Tdm.Xml})
    data = Ndm.Xml.decode(bytes, collection, families)
    {:ok, if(collection, do: Enum.map(data, &message/1), else: message(data))}
  rescue
    e in ParseError -> {:error, e}
  end

  defp message({type, h, segments}),
    do: struct!(Map.fetch!(@models, type), header: h, segments: segments)
end
