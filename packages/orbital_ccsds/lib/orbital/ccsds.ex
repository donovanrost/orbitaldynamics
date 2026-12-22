defmodule Orbital.Ccsds do
  @moduledoc "Reads orbit, tracking, conjunction and attitude data messages in KVN or XML, including XML NDM collections."
  alias Orbital.Ccsds.{Adm, Aem, Apm, Cdm, Odm, Tdm, ParseError, Ndm}

  @models %{
    aem: Aem,
    apm: Apm,
    opm: Orbital.Ccsds.Opm,
    omm: Orbital.Ccsds.Omm,
    oem: Orbital.Ccsds.Oem,
    tdm: Tdm
  }
  @families Map.merge(Odm.Xml.families(), %{
              "aem" => {:aem, Adm.Xml},
              "apm" => {:apm, Adm.Xml},
              "tdm" => {:tdm, Tdm.Xml},
              "cdm" => {:cdm, Cdm.Xml}
            })
  @kvn_decoders [
    {"CCSDS_AEM_VERS", Aem},
    {"CCSDS_APM_VERS", Apm},
    {"CCSDS_TDM_VERS", Tdm},
    {"CCSDS_CDM_VERS", Cdm}
  ]
  def decode(bytes, opts \\ []) do
    bytes = String.trim_leading(bytes, "\uFEFF")
    input = String.trim_leading(bytes)

    cond do
      String.starts_with?(input, "<") -> xml(bytes, false)
      true -> kvn(input, bytes, opts)
    end
  end

  for {prefix, module} <- @kvn_decoders do
    defp kvn(unquote(prefix) <> _, bytes, opts), do: unquote(module).decode(bytes, opts)
  end

  defp kvn(_, bytes, _), do: Odm.Codec.decode(bytes, nil)

  @doc false
  def reduce_omm(bytes, opts, acc, fun), do: Odm.Codec.reduce(bytes, opts, @families, acc, fun)

  def decode_ndm(bytes, _opts \\ []), do: xml(String.trim_leading(bytes, "\uFEFF"), true)

  defp xml(bytes, collection) do
    data = Ndm.Xml.decode(bytes, collection, @families)
    {:ok, if(collection, do: Enum.map(data, &message/1), else: message(data))}
  rescue
    e in ParseError -> {:error, e}
  end

  defp message(%Cdm{} = message), do: message

  defp message({type, h, segments}),
    do: struct!(Map.fetch!(@models, type), header: h, segments: segments)
end
