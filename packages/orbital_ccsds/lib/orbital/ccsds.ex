defmodule Orbital.Ccsds do
  @moduledoc "Reads orbit, tracking, conjunction and attitude data messages in KVN or XML, including XML NDM collections."
  alias Orbital.Ccsds.{Adm, Aem, Apm, Cdm, Odm, Tdm, ParseError, Ndm}

  @models %{
    aem: Aem,
    apm: Apm,
    opm: Orbital.Ccsds.Opm,
    omm: Orbital.Ccsds.Omm,
    tdm: Tdm
  }
  @families Map.merge(Odm.Xml.families(), %{
              "aem" => {:aem, Adm.Xml},
              "apm" => {:apm, Adm.Xml},
              "acm" => {:acm, Orbital.Ccsds.Acm.Codec},
              "ocm" => {:ocm, Orbital.Ccsds.Ocm.Codec},
              "tdm" => {:tdm, Tdm.Xml},
              "cdm" => {:cdm, Cdm.Xml}
            })
  @kvn_decoders [
    {"CCSDS_AEM_VERS", Aem},
    {"CCSDS_APM_VERS", Apm},
    {"CCSDS_OEM_VERS", Orbital.Ccsds.Oem},
    {"CCSDS_ACM_VERS", Orbital.Ccsds.Acm},
    {"CCSDS_OCM_VERS", Orbital.Ccsds.Ocm},
    {"CCSDS_TDM_VERS", Tdm}
  ]
  def decode(bytes, opts \\ []) do
    input = String.trim_leading(bytes, "\uFEFF")
    prefix = String.trim_leading(input)

    cond do
      String.starts_with?(prefix, "<") -> xml(bytes, false, opts)
      true -> kvn(prefix, input, opts)
    end
  end

  for {prefix, module} <- @kvn_decoders do
    defp kvn(unquote(prefix) <> _, bytes, opts), do: unquote(module).decode(bytes, opts)
  end

  defp kvn("CCSDS_CDM_VERS" <> _, bytes, opts), do: Cdm.decode(bytes, cdm_options(opts))
  defp kvn(_, bytes, _), do: Odm.Codec.decode(bytes, nil)

  @doc false
  def reduce_omm(bytes, opts, acc, fun), do: Odm.Codec.reduce(bytes, opts, @families, acc, fun)

  def decode_ndm(bytes, opts \\ []), do: xml(bytes, true, opts)

  defp cdm_options(opts), do: for({:cdm_profile, p} <- opts, do: {:profile, p})

  defp xml(bytes, collection, opts) do
    init = opts |> cdm_options() |> Cdm.profile() |> Cdm.configure()
    data = Ndm.Xml.decode(bytes, collection, @families, init)
    {:ok, if(collection, do: Enum.map(data, &message/1), else: message(data))}
  rescue
    e in ParseError -> {:error, e}
  end

  defp message(%Orbital.Ccsds.Oem{} = message), do: message
  defp message(%Orbital.Ccsds.Acm{} = message), do: message
  defp message(%Orbital.Ccsds.Ocm{} = message), do: message
  defp message(%Cdm{} = message), do: message

  defp message({type, h, segments}),
    do: struct!(Map.fetch!(@models, type), header: h, segments: segments)
end
