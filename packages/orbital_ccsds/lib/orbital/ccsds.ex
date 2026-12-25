defmodule Orbital.Ccsds do
  @moduledoc "Reads and writes orbit, tracking, conjunction and attitude data messages in KVN or XML, including XML NDM collections."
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

  @doc "Read a combined XML document into an Ndm struct with ordered messages and root metadata."
  def decode_ndm(bytes, opts \\ []), do: xml(bytes, true, opts)

  @doc "Write an XML NDM collection, optionally specifying a common schema edition."
  def encode_ndm(doc, opts \\ []) do
    with {:ok, data} <- encode_ndm_to_iodata(doc, opts), do: {:ok, IO.iodata_to_binary(data)}
  end

  @doc "Like encode_ndm/2, returning nested iodata without flattening members."
  def encode_ndm_to_iodata(doc, opts \\ []) do
    {:ok, Ndm.Collection.write(doc, opts, &write_member/2)}
  rescue
    e in ParseError -> {:error, e}
  end

  for {type, module} <-
        Map.merge(@models, %{
          cdm: Cdm,
          oem: Orbital.Ccsds.Oem,
          acm: Orbital.Ccsds.Acm,
          ocm: Orbital.Ccsds.Ocm
        }) do
    defp write_member(%unquote(module){} = msg, mask) do
      next = Ndm.Collection.admit(mask, unquote(type), msg)
      {member(unquote(type), msg), next}
    end
  end

  defp write_member(_, _), do: ParseError.fail(:unsupported_message, nil, "ndm")

  defp member(type, m) when type in [:opm, :omm, :oem],
    do: Odm.Writer.write(type, m, [format: :xml], :member)

  defp member(type, m) when type in [:apm, :aem],
    do: Adm.Writer.write(m, type, [format: :xml], :member)

  defp member(:tdm, m), do: Tdm.Writer.write(m, [format: :xml], :member)
  defp member(:cdm, m), do: Cdm.Writer.write(m, [format: :xml], :member)

  defp member(:acm, m),
    do:
      Ndm.Comprehensive.Writer.write(
        m,
        [format: :xml],
        Orbital.Ccsds.Acm.Fields.config(),
        :member
      )

  defp member(:ocm, m),
    do:
      Ndm.Comprehensive.Writer.write(
        m,
        [format: :xml],
        Orbital.Ccsds.Ocm.Fields.config(),
        :member
      )

  defp cdm_options(opts), do: for({:cdm_profile, p} <- opts, do: {:profile, p})

  defp xml(bytes, collection, opts) do
    init = opts |> cdm_options() |> Cdm.profile() |> Cdm.configure()
    {:ok, Ndm.Xml.decode(bytes, collection, @families, init, &message/1)}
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
