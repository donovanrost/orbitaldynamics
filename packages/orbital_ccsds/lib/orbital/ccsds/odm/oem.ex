defmodule Orbital.Ccsds.Oem do
  @moduledoc "Orbit Ephemeris Message in native units. Segment and row indices start at zero."
  alias Orbital.Ccsds.{Epoch, Frame, Ndm, Odm.Codec, Oem.Collector, Oem.Decoder}
  alias Orbital.Foundation.StateVector
  defstruct header: %Orbital.Ccsds.Header{}, segments: []

  def decode(bytes, opts \\ []), do: collect([bytes], opts)

  def decode_file(path, opts \\ []) do
    collect(File.stream!(path, 65_536), opts)
  rescue
    e in File.Error -> {:error, e.reason}
  end

  defp collect(chunks, opts) do
    with {:ok, a} <- reduce(chunks, nil, &Collector.event/2, opts), do: {:ok, Collector.finish(a)}
  end

  @doc "Fold decoder events over an enumerable of binary chunks."
  def reduce(chunks, acc, fun, opts \\ []),
    do: Ndm.Decoder.reduce(chunks, acc, fun, Decoder.new(opts))

  @doc "Lazily emit events from binary chunks. Raises ParseError for malformed input."
  def stream(chunks, opts \\ []), do: Ndm.Decoder.stream(chunks, Decoder.new(opts))
  def encode(%__MODULE__{} = msg, opts \\ []), do: Codec.encode(:oem, msg, opts, false)
  def encode_to_iodata(%__MODULE__{} = msg, opts \\ []), do: Codec.encode(:oem, msg, opts, true)

  @doc "Resolve position and velocity in the segment frame, converting civil labels to TAI."
  def states(msg, i, opts \\ []) do
    with {:ok, s} <- segment(msg, i),
         {:ok, frame} <- Frame.resolve(s.metadata["REF_FRAME"], s.metadata["CENTER_NAME"], opts) do
      Enum.reduce_while(s.states, {:ok, []}, fn row, {:ok, acc} ->
        case Epoch.instant(elem(row, 0), s.metadata["TIME_SYSTEM"]) do
          {:ok, t} ->
            state =
              StateVector.new!(
                {elem(row, 1), elem(row, 2), elem(row, 3)},
                {elem(row, 4), elem(row, 5), elem(row, 6)},
                t,
                frame
              )

            {:cont, {:ok, [state | acc]}}

          error ->
            {:halt, error}
        end
      end)
      |> case do
        {:ok, states} -> {:ok, Enum.reverse(states)}
        error -> error
      end
    end
  end

  def covariances(msg, i) do
    with {:ok, s} <- segment(msg, i), do: {:ok, Enum.to_list(s.covariances)}
  end

  defp segment(msg, i) do
    case is_integer(i) and i >= 0 and Enum.fetch(msg.segments, i) do
      {:ok, s} -> {:ok, s}
      _ -> {:error, :unknown_segment}
    end
  end
end
