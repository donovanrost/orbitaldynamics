defmodule Orbital.Ccsds.Acm do
  @moduledoc "Attitude Comprehensive Message 2.0. Fields retain CCSDS units. History indices start at zero."
  alias Orbital.Ccsds.{Header, ParseError}
  alias Orbital.Ccsds.Acm.{Decoder, Fields, Views}
  alias Orbital.Ccsds.Ndm.Comprehensive.{Collector, Writer}

  defstruct header: %Header{version: "2.0"},
            metadata: %{},
            comments: [],
            attitudes: [],
            physical: nil,
            covariances: [],
            maneuvers: [],
            determination: nil,
            user_defined: nil

  def decode(bytes, opts \\ []), do: collect(Collector.chunks(bytes), opts)

  def decode_file(path, opts \\ []) do
    collect(File.stream!(path, 65_536), opts)
  rescue
    e in File.Error -> {:error, e.reason}
  end

  defp collect(chunks, opts) do
    with {:ok, a} <- reduce(chunks, Fields.config(), &Collector.event/2, opts),
         do: {:ok, Collector.finish(a)}
  end

  def rows(block), do: Enum.to_list(block.rows)
  defdelegate epoch(message, tag), to: Views
  defdelegate attitudes(message, index), to: Views
  defdelegate covariances(message, index), to: Views
  @doc "Fold decoder events over binary chunks."
  def reduce(chunks, acc, fun, opts \\ []),
    do: Orbital.Ccsds.Ndm.Decoder.reduce(chunks, acc, fun, Decoder.new(opts))

  @doc "Lazily emit events, raising ParseError on malformed input."
  def stream(chunks, opts \\ []), do: Orbital.Ccsds.Ndm.Decoder.stream(chunks, Decoder.new(opts))

  def encode_to_iodata(%__MODULE__{} = message, opts \\ []) do
    {:ok, Writer.write(message, opts, Fields.config())}
  rescue
    e in ParseError -> {:error, e}
  end

  def encode(%__MODULE__{} = message, opts \\ []) do
    with {:ok, data} <- encode_to_iodata(message, opts), do: {:ok, IO.iodata_to_binary(data)}
  end
end
