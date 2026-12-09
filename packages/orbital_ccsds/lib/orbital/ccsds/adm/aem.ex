defmodule Orbital.Ccsds.Aem do
  @moduledoc "CCSDS Attitude Ephemeris Message, ADM versions 1.0 and 2.0."
  alias Orbital.Ccsds.{Adm, Header, ParseError}
  defstruct header: %Header{version: "2.0"}, segments: []

  @doc "Return convention-resolved attitudes for one decoded segment."
  def attitude(segment), do: Adm.Attitude.aem(segment)

  def decode(bytes, _opts \\ []) do
    input = String.trim_leading(bytes, "\uFEFF")

    {:aem, h, s} =
      if String.starts_with?(String.trim_leading(input), "<"),
        do: Orbital.Ccsds.Ndm.Xml.decode(input, false, %{"aem" => {:aem, Adm.Xml}}),
        else: Adm.Kvn.decode(input, :aem)

    {:ok, %__MODULE__{header: h, segments: s}}
  rescue
    e in ParseError -> {:error, e}
  end

  def encode_to_iodata(%__MODULE__{} = msg, opts \\ []) do
    {:ok, Adm.Writer.write(msg, :aem, opts)}
  rescue
    e in ParseError -> {:error, e}
  end

  def encode(msg, opts \\ []) do
    with {:ok, data} <- encode_to_iodata(msg, opts), do: {:ok, IO.iodata_to_binary(data)}
  end
end
