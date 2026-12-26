defmodule Orbital.Ccsds.Cdm.Coordination do
  @moduledoc """
  Read the civil coordination profile of the conjunction data message.
  JSON is the default. Select CSV, KVN or XML with `format:`.
  """
  alias Orbital.Ccsds.Cdm.Coordination.{Csv, Json, Document}
  alias Orbital.Ccsds.ParseError

  @doc "Decode exactly one message, including a one-element bulk envelope."
  def decode(bytes, opts \\ []) do
    case opts do
      [format: f] when f in [:xml, :kvn] ->
        {:ok, Document.decode(bytes, f)}

      _ ->
        case reduce([bytes], nil, &single/2, opts) do
          {:ok, nil} -> ParseError.fail(:missing_message, nil, "CDM")
          {:ok, result} -> result
          error -> error
        end
    end
  rescue
    e in ParseError -> {:error, member(e)}
  end

  defp single(result, nil), do: result

  defp single(_, _) do
    ParseError.fail(:multiple_messages, nil, "CDM")
  rescue
    e in ParseError -> raise ParseError.member(e, 2)
  end

  @doc "Fold tagged JSON or CSV records. Syntax and envelope errors invalidate the fold."
  def reduce(chunks, acc, fun, opts \\ []) do
    events(chunks, opts)
    |> Enum.reduce_while({:ok, acc}, fn
      {:fatal, e}, _ -> {:halt, {:error, e}}
      row, {:ok, a} -> {:cont, {:ok, fun.(row, a)}}
    end)
  end

  @doc "Stream tagged JSON or CSV records. Raises ParseError on malformed input or an invalid envelope."
  def stream(chunks, opts \\ []) do
    Stream.map(events(chunks, opts), fn
      {:fatal, e} -> raise e
      row -> row
    end)
  end

  defp events(chunks, opts) do
    parser =
      case opts do
        [] -> Json
        [format: :json] -> Json
        [format: :csv] -> Csv
        _ -> ParseError.fail(:invalid_option, nil, "format")
      end

    chunks
    |> Stream.flat_map(&parts/1)
    |> Stream.concat([:eof])
    |> Stream.transform(parser.new(), fn
      _, :stop ->
        {:halt, :stop}

      chunk, state ->
        try do
          parser.feed(state, chunk)
        rescue
          e in ParseError -> {[{:fatal, member(e)}], :stop}
        end
    end)
  rescue
    e in ParseError -> [{:fatal, member(e)}]
  end

  defp parts(bytes) when byte_size(bytes) <= 65536, do: [bytes]

  defp parts(bytes),
    do:
      Stream.unfold(bytes, fn
        "" -> nil
        <<part::binary-size(65536), rest::binary>> -> {part, rest}
        tail -> {tail, ""}
      end)

  defp member(%{member: nil} = e), do: ParseError.member(e, 1)
  defp member(e), do: e
end
