defmodule Orbital.Ccsds.Ndm.Decoder do
  @moduledoc false
  alias Orbital.Ccsds.{ParseError, Ndm, Syntax}
  defstruct [:format, :size, :state, :kvn, :families, :shortcut, bom: "", prefix: nil]

  def new(opts, kvn, families, shortcut) do
    format = Keyword.get(opts, :format, :auto)
    size = Keyword.get(opts, :batch_size, 1024)

    unless format in [:auto, :xml, :kvn] and is_integer(size) and size > 0,
      do: raise(ArgumentError, "invalid incremental decoder options")

    %__MODULE__{format: format, size: size, kvn: kvn, families: families, shortcut: shortcut}
  end

  @doc "Feed one binary. Returns {:ok, decoder, accumulator} or {:error, parse_error}."
  def feed(dec, chunk, acc, sink) when is_binary(chunk) do
    if chunk == "", do: {:ok, dec, acc}, else: push(dec, chunk, acc, sink)
  rescue
    e in ParseError -> {:error, e}
  end

  defp push(%{bom: bom} = d, chunk, a, f) when is_binary(bom) do
    bytes = if bom == "", do: chunk, else: bom <> chunk

    case bytes do
      part when part in [<<239>>, <<239, 187>>] -> {:ok, %{d | bom: part}, a}
      <<"\uFEFF", rest::binary>> -> push(%{d | bom: nil}, rest, a, f)
      _ -> push(%{d | bom: nil}, bytes, a, f)
    end
  end

  defp push(%{format: :auto} = d, bytes, a, f) do
    case prefix(bytes) do
      "" ->
        # Until the first non-space, track both line conventions without retaining padding.
        {kvn, xml} = d.prefix || {d.kvn.new(d.size), Syntax.Xml.new()}
        kvn = padding(kvn, bytes, d.kvn)
        {xml, _} = Syntax.Xml.feed(xml, bytes, nil, nil)
        {:ok, %{d | prefix: {kvn, xml}}, a}

      "<" <> _ ->
        push(%{d | format: :xml}, bytes, a, f)

      _ ->
        push(%{d | format: :kvn}, bytes, a, f)
    end
  end

  defp push(%{format: :kvn} = d, bytes, a, f) do
    state = d.state || if(d.prefix, do: elem(d.prefix, 0), else: d.kvn.new(d.size))
    if is_exception(state), do: raise(state)
    {state, a} = d.kvn.feed(state, bytes, a, f)
    {:ok, %{d | state: state, prefix: nil}, a}
  end

  defp push(%{format: :xml} = d, bytes, a, f) do
    {parser, s} =
      d.state ||
        {if(d.prefix, do: elem(d.prefix, 1), else: Syntax.Xml.new()),
         Ndm.Xml.new(false, d.families, nil, nil, fn result, _ -> result end)}

    bind = fn b -> %{b | sink: f, acc: a, batch_size: d.size, collect: false} end
    s = if s.builder, do: %{s | builder: bind.(s.builder)}, else: %{s | init: bind, messages: a}

    {parser, s} =
      Syntax.Xml.feed(%{parser | shortcut: d.shortcut}, bytes, s, &Ndm.Xml.handle/3)

    {s, a} =
      if s.builder do
        {%{s | builder: %{s.builder | sink: nil, acc: nil}}, s.builder.acc}
      else
        {s, s.messages}
      end

    {:ok, %{d | state: {parser, %{s | init: nil, messages: nil}}, prefix: nil}, a}
  end

  defp prefix(<<c, rest::binary>>) when c in [9, 10, 13, 32], do: prefix(rest)
  defp prefix(bytes), do: bytes

  defp padding(%ParseError{} = e, _, _), do: e

  defp padding(kvn, bytes, mod) do
    elem(mod.feed(kvn, bytes, nil, nil), 0)
  rescue
    e in ParseError -> e
  end

  @doc "Validate end of input and flush any final events. Returns {:ok, acc} or {:error, error}."
  def finish(d, a, f) do
    case d do
      %{format: :xml, state: {parser, s}} ->
        Syntax.Xml.finish(parser, s)
        {:ok, a}

      %{format: :xml} ->
        ParseError.fail(:invalid_xml, 1, "XML")

      _ ->
        state = d.state || if(d.prefix, do: elem(d.prefix, 0), else: d.kvn.new(d.size))
        if is_exception(state), do: raise(state)
        {:ok, d.kvn.finish(state, a, f)}
    end
  rescue
    e in ParseError -> {:error, e}
  end

  @doc "Fold decoder events over an enumerable of binary chunks. See `Decoder`."
  def reduce(chunks, acc, fun, decoder) do
    result =
      Enum.reduce_while(chunks, {:ok, decoder, acc}, fn chunk, {:ok, dec, a} ->
        case feed(dec, chunk, a, fun) do
          {:ok, _, _} = next -> {:cont, next}
          error -> {:halt, error}
        end
      end)

    with {:ok, dec, a} <- result, do: finish(dec, a, fun)
  end

  @doc "Lazily emit events from binary chunks. Raises `ParseError` on malformed input."
  def stream(chunks, decoder) do
    sink = fn event, events -> [event | events] end

    Stream.transform(
      chunks,
      fn -> decoder end,
      fn chunk, dec ->
        case feed(dec, chunk, [], sink) do
          {:ok, dec, events} -> {Enum.reverse(events), dec}
          {:error, e} -> raise e
        end
      end,
      fn dec ->
        case finish(dec, [], sink) do
          {:ok, events} -> {Enum.reverse(events), dec}
          {:error, e} -> raise e
        end
      end,
      fn _ -> :ok end
    )
  end
end
