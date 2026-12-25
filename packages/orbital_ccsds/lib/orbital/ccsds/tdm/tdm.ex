defmodule Orbital.Ccsds.Tdm do
  @moduledoc "CCSDS Tracking Data Message. Measurements retain source order, epoch text and native units."
  alias Orbital.Ccsds.{Header, Epoch, ParseError}
  alias Orbital.Ccsds.Tdm.{Decoder, Collector, Writer, Tracking}
  defstruct header: %Header{version: "2.0"}, segments: []

  @doc "Decode a binary, collecting all segments and observations."
  def decode(bytes, opts \\ []) do
    # The live input counts against the process binary heap throughout the
    # fold. Leave room for it so collections can promote completed batches
    # instead of repeatedly sweeping the entire growing model.
    words = div(2 * :binary.referenced_byte_size(bytes), :erlang.system_info(:wordsize))
    {:garbage_collection, gc} = Process.info(self(), :garbage_collection)

    if words > gc[:min_bin_vheap_size] do
      previous = Process.flag(:min_bin_vheap_size, words)

      try do
        collect([bytes], opts)
      after
        Process.flag(:min_bin_vheap_size, previous)
      end
    else
      collect([bytes], opts)
    end
  end

  @doc """
  Read 64 KiB chunks and collect the complete message. Returns `{:ok, message}`,
  `{:error, posix_atom}` for file errors or `{:error, %ParseError{}}` for format errors.
  """
  def decode_file(path, opts \\ []) do
    collect(File.stream!(path, 65_536), opts)
  rescue
    e in File.Error -> {:error, e.reason}
  end

  defp collect(chunks, opts) do
    with {:ok, acc} <- reduce(chunks, nil, &Collector.event/2, opts) do
      {:tdm, header, segments} = Collector.finish(acc)
      {:ok, %__MODULE__{header: header, segments: segments}}
    end
  end

  @doc "Fold decoder events over an enumerable of binary chunks. See `Decoder`."
  def reduce(chunks, acc, fun, opts \\ []) do
    result =
      Enum.reduce_while(chunks, {:ok, Decoder.new(opts), acc}, fn chunk, {:ok, dec, a} ->
        case Decoder.feed(dec, chunk, a, fun) do
          {:ok, _, _} = next -> {:cont, next}
          error -> {:halt, error}
        end
      end)

    with {:ok, dec, a} <- result, do: Decoder.finish(dec, a, fun)
  end

  @doc "Lazily emit events from binary chunks. Raises `ParseError` on malformed input."
  def stream(chunks, opts \\ []) do
    sink = fn event, events -> [event | events] end

    Stream.transform(
      chunks,
      fn -> Decoder.new(opts) end,
      fn chunk, dec ->
        case Decoder.feed(dec, chunk, [], sink) do
          {:ok, dec, events} -> {Enum.reverse(events), dec}
          {:error, e} -> raise e
        end
      end,
      fn dec ->
        case Decoder.finish(dec, [], sink) do
          {:ok, events} -> {Enum.reverse(events), dec}
          {:error, e} -> raise e
        end
      end,
      fn _ -> :ok end
    )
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
