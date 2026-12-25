defmodule Orbital.Ccsds.Tdm.Decoder do
  @moduledoc """
  Incremental tracking decoder for push sources. Pass the returned decoder and
  accumulator to each successive call and finish once at end of input.

  The sink takes an event and the accumulator and returns the next accumulator.
  Events are `{:header, header}`, `{:segment, index, segment}` (validated metadata
  with no observations), `{:observations, index, triples}` and
  `{:segment_end, index, data_comments}`. Indices start at zero. Events describe
  a prefix until finish succeeds. A later failure cannot undo sink side effects.
  """
  alias Orbital.Ccsds.{ParseError, Ndm, Syntax, Tdm.Kvn, Tdm.Xml}
  defstruct [:format, :size, :state, bom: "", prefix: nil]

  @doc "Choose :format (:auto, :kvn or :xml) and a positive :batch_size (default 1024)."
  def new(opts \\ []) do
    format = Keyword.get(opts, :format, :auto)
    size = Keyword.get(opts, :batch_size, 1024)

    unless format in [:auto, :xml, :kvn] and is_integer(size) and size > 0,
      do: raise(ArgumentError, "invalid TDM decoder options")

    %__MODULE__{format: format, size: size}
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
        {kvn, xml} = d.prefix || {Kvn.new(d.size), Syntax.Xml.new()}
        kvn = padding(kvn, bytes)
        {xml, _} = Syntax.Xml.feed(xml, bytes, nil, nil)
        {:ok, %{d | prefix: {kvn, xml}}, a}

      "<" <> _ ->
        push(%{d | format: :xml}, bytes, a, f)

      _ ->
        push(%{d | format: :kvn}, bytes, a, f)
    end
  end

  defp push(%{format: :kvn} = d, bytes, a, f) do
    state = d.state || if(d.prefix, do: elem(d.prefix, 0), else: Kvn.new(d.size))
    if is_exception(state), do: raise(state)
    {state, a} = Kvn.feed(state, bytes, a, f)
    {:ok, %{d | state: state, prefix: nil}, a}
  end

  defp push(%{format: :xml} = d, bytes, a, f) do
    {parser, s} =
      d.state ||
        {if(d.prefix, do: elem(d.prefix, 1), else: Syntax.Xml.new()),
         Ndm.Xml.new(false, %{"tdm" => {:tdm, Xml}}, nil, nil, fn result, _ -> result end)}

    bind = fn b -> %{b | sink: f, acc: a, batch_size: d.size, collect: false} end
    s = if s.builder, do: %{s | builder: bind.(s.builder)}, else: %{s | init: bind, messages: a}

    {parser, s} =
      Syntax.Xml.feed(%{parser | shortcut: &Xml.shortcut/5}, bytes, s, &Ndm.Xml.handle/3)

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

  defp padding(%ParseError{} = e, _), do: e

  defp padding(kvn, bytes) do
    elem(Kvn.feed(kvn, bytes, nil, nil), 0)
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
        state = d.state || if(d.prefix, do: elem(d.prefix, 0), else: Kvn.new(d.size))
        if is_exception(state), do: raise(state)
        {:ok, Kvn.finish(state, a, f)}
    end
  rescue
    e in ParseError -> {:error, e}
  end
end
