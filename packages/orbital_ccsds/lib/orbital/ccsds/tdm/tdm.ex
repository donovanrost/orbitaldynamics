defmodule Orbital.Ccsds.Tdm do
  @moduledoc "CCSDS Tracking Data Message. Measurements retain source order, epoch text and native units."
  alias Orbital.Ccsds.{Header, Epoch, ParseError}
  alias Orbital.Ccsds.Tdm.{Kvn, Xml, Writer, Tracking}
  defstruct header: %Header{version: "2.0"}, segments: []

  def decode(bytes, _opts \\ []) do
    bytes = String.trim_leading(bytes, "\uFEFF")

    {:tdm, header, segments} =
      if String.starts_with?(String.trim_leading(bytes), "<"),
        do: Orbital.Ccsds.Ndm.Xml.decode(bytes, false, %{"tdm" => {:tdm, Xml}}),
        else: Kvn.decode(bytes)

    {:ok, %__MODULE__{header: header, segments: segments}}
  rescue
    e in ParseError -> {:error, e}
  end

  def encode_to_iodata(%__MODULE__{} = message, opts \\ []) do
    {:ok, Writer.write(message, opts)}
  rescue
    e in ParseError -> {:error, e}
  end

  def encode(%__MODULE__{} = message, opts \\ []) do
    with {:ok, data} <- encode_to_iodata(message, opts), do: {:ok, IO.iodata_to_binary(data)}
  end

  def tracking(segment), do: Tracking.from_metadata(segment.metadata)

  def series(segment, keyword),
    do: for({^keyword, epoch, value} <- segment.observations, do: {epoch, value})

  def to_epoch(segment, text),
    do: Epoch.to_epoch(text, String.upcase(segment.metadata["TIME_SYSTEM"]))

  def same_participant?(a, b), do: normalize(a) == normalize(b)

  defp normalize(name),
    do: name |> String.upcase() |> String.replace(~r/[ _]+/, " ") |> String.trim()
end
