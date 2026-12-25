defmodule Orbital.Ccsds.Cdm.Collection do
  @moduledoc """
  Fold a CDM-only XML NDM document without collecting its messages.
  The callback receives `{:ok, cdm}` or `{:error, parse_error}` and the accumulator.
  XML and envelope errors invalidate the whole fold, including earlier results.
  """
  alias Orbital.Ccsds.{Cdm, Ndm, ParseError, Syntax}

  def reduce(chunks, acc, fun, opts \\ []) do
    chunks |> Enum.reduce(new(acc, fun, opts), &feed(&2, &1)) |> finish()
  rescue
    e in ParseError -> {:error, e}
  end

  @doc "Start a push fold. feed/2 and finish/1 raise ParseError on document errors."
  def new(acc, fun, opts) do
    init = Cdm.configure(Cdm.profile(opts))

    state =
      Ndm.Xml.new(true, %{"cdm" => {:cdm, Cdm.Xml}}, init, acc, fn m, _ -> m end)

    handler = fn event, line, s -> handle(event, line, s, fun) end

    {Syntax.Xml.new(), {state, 0}, "", handler}
  end

  def feed({parser, s, prefix, handler}, chunk) do
    bytes = if prefix, do: prefix <> chunk, else: chunk

    case {prefix, bytes} do
      {p, b} when is_binary(p) and b in ["", <<239>>, <<239, 187>>] ->
        {parser, s, b, handler}

      _ ->
        bytes =
          case {prefix, bytes} do
            {p, <<"\uFEFF", rest::binary>>} when is_binary(p) -> rest
            _ -> bytes
          end

        {parser, s} = Syntax.Xml.feed(parser, bytes, s, handler)
        {parser, s, nil, handler}
    end
  end

  def finish({parser, {state, _}, prefix, _}) do
    if prefix, do: ParseError.fail(:invalid_xml, 1, "XML")
    Syntax.Xml.finish(parser, state)
    unless state.started, do: ParseError.fail(:unsupported_message, nil, "root")
    {:ok, state.messages}
  end

  # After a semantic error only the syntax parser advances until the member
  # closes. Its namespace and matching-tag checks remain active throughout.
  defp handle(event, _, {s, n}, _) when n > 0, do: {s, n + delta(event)}

  defp handle(event, line, {s, 0}, fun) do
    case advance(event, line, s) do
      {:rejected, e, next, depth} ->
        {%{next | messages: fun.({:error, e}, s.messages)}, depth}

      next when next.member != s.member ->
        {%{next | messages: fun.({:ok, next.messages}, s.messages)}, 0}

      next ->
        # The envelope needs only a sentinel to enforce MESSAGE_ID ordering.
        {if(next.comments == [], do: next, else: %{next | comments: [true]}), 0}
    end
  end

  defp advance(event, line, s) do
    Ndm.Xml.handle(event, line, s)
  rescue
    e in ParseError ->
      unless s.family != nil or (s.stack == ["ndm"] and cdm?(event)),
        do: reraise(e, __STACKTRACE__)

      depth = length(s.stack) - 1 + delta(event)

      {:rejected, ParseError.member(e, s.member),
       %{
         s
         | stack: ["ndm"],
           family: nil,
           builder: nil,
           started: true,
           member: s.member + 1
       }, depth}
  end

  defp cdm?({:start, _, "cdm", _}), do: true
  defp cdm?({:leaf, _, "cdm", _, _, _}), do: true
  defp cdm?(_), do: false
  defp delta({:start, _, _, _}), do: 1
  defp delta(:end), do: -1
  defp delta(_), do: 0
end
