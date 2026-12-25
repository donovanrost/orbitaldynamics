defmodule Orbital.Ccsds.Syntax.Xml do
  @moduledoc false
  import Orbital.Ccsds.Syntax.Xml.Lexical
  alias Orbital.Ccsds.Syntax.Xml.Tag

  @limit 1_048_576
  @declaration ~r/\A[ \t\n]+version[ \t\n]*=[ \t\n]*(["'])1\.0\1(?:[ \t\n]+encoding[ \t\n]*=[ \t\n]*(["'])([a-zA-Z][a-zA-Z0-9._-]*)\2)?(?:[ \t\n]+standalone[ \t\n]*=[ \t\n]*(["'])(?:yes|no)\4)?[ \t\n]*\z/

  alias Orbital.Ccsds.{ParseError, Syntax.Xml.Scanner}

  defstruct stack: [],
            shortcut: nil,
            line: 1,
            phase: :initial,
            carry: nil,
            cr: false,
            text: [],
            size: 0,
            start: nil

  def new, do: %__MODULE__{}

  def reduce(bytes, state, handler, shortcut \\ nil) do
    bytes =
      case bytes do
        <<"\uFEFF", rest::binary>> -> rest
        _ -> bytes
      end

    {parser, state} = feed(%__MODULE__{shortcut: shortcut}, bytes, state, handler)
    finish(parser, state)
    state
  end

  def feed(parser, "", state, _), do: {parser, state}

  def feed(parser, bytes, state, handler) do
    bytes =
      case bytes do
        <<"\n", tail::binary>> when parser.cr -> tail
        _ -> bytes
      end

    parser = %{parser | cr: false}

    if :binary.match(bytes, "\r") == :nomatch,
      do: loop(bytes, parser, state, handler),
      else: normalize(bytes, parser, state, handler)
  end

  # Bound CR normalization even when the caller supplies a whole file.
  defp normalize(<<part::binary-size(65536), rest::binary>>, p, s, h) when rest != "" do
    {p, s} = normalize_part(part, p, s, h)
    feed(p, rest, s, h)
  end

  defp normalize(bytes, p, s, h), do: normalize_part(bytes, p, s, h)

  defp normalize_part(bytes, p, s, h) do
    loop(
      :binary.replace(bytes, ["\r\n", "\r"], "\n", [:global]),
      %{p | cr: :binary.last(bytes) == 13},
      s,
      h
    )
  end

  def finish(%{phase: :done, carry: nil, stack: []}, _), do: :ok

  def finish(p, s) do
    line =
      case p.carry do
        {_, _, bytes} -> lines(bytes, p.line)
        _ -> p.line
      end

    invalid(line)
  rescue
    e in ParseError -> raise locate(e, s)
  end

  defp locate(error, state), do: ParseError.locate(error, state)

  defp loop("", p, s, _), do: {p, s}

  # Run adjacent leaves without rebuilding the parser for each sibling.
  defp loop(
         <<"\n<", c, _::binary>> = bytes,
         %{carry: nil, start: nil, text: [], stack: [{_, scope} | _]} = p,
         s,
         h
       )
       when c in ?A..?Z do
    {rest, line, s} = siblings(bytes, p.line, s, h, Map.fetch!(scope, ""), length(p.stack))
    {rest, p, s} = step(rest, %{p | line: line}, s, h)
    loop(rest, p, s, h)
  end

  defp loop(bytes, p, s, h) do
    {rest, p, s} = step(bytes, p, s, h)
    loop(rest, p, s, h)
  end

  defp siblings(<<"\n<", tail::binary>> = bytes, line, s, h, ns, depth) when depth < 64 do
    sibling(tail, bytes, line, s, h, ns, depth)
  end

  defp siblings(<<"\n", c, _::binary>> = bytes, line, s, h, ns, depth)
       when depth < 64 and c in [9, 32] do
    case next_line(bytes) do
      "<" <> tail -> sibling(tail, bytes, line, s, h, ns, depth)
      _ -> {bytes, line, s}
    end
  end

  defp siblings(bytes, line, s, _, _, _), do: {bytes, line, s}

  defp sibling(tail, bytes, line, s, h, ns, depth) do
    case leaf(tail) do
      {key, attrs, text, rest} when rest != "" ->
        next = dispatch(h, {:leaf, ns, key, attrs, text, line + 1}, line + 1, s)
        siblings(rest, line + 1, next, h, ns, depth)

      _ ->
        {bytes, line, s}
    end
  end

  defp dispatch(h, event, line, s) do
    h.(event, line, s)
  rescue
    e in ParseError -> raise locate(e, s)
  end

  defp step(bytes, p, s, h) do
    case p do
      %{carry: nil, stack: []} ->
        {rest, line} = space(bytes, p.line)

        p =
          if bytes == rest,
            do: p,
            else: %{p | line: line, phase: if(p.phase == :initial, do: :prolog, else: p.phase)}

        case rest do
          "" -> {"", p, s}
          "<" <> _ -> token(Scanner.next(rest, line), p, s, h)
          _ -> invalid(line, "trailing content")
        end

      %{carry: {:prefix, "<"}, stack: [_ | _]} ->
        inside("<" <> bytes, %{p | carry: nil}, s, h)

      %{carry: nil} ->
        inside(bytes, p, s, h)

      %{carry: carry} ->
        token(Scanner.resume(carry, bytes, p.line), %{p | carry: nil}, s, h)
    end
  rescue
    e in ParseError -> raise locate(e, s)
  end

  # Only skip horizontal padding after one newline. In particular, a
  # newline before the closing tag of a pending leaf is part of its text.
  def next_line("\n" <> bytes), do: indent(bytes, @limit - 1)
  def next_line(_), do: nil

  defp indent(<<c, rest::binary>>, left) when c in [9, 32] and left > 0,
    do: indent(rest, left - 1)

  defp indent(bytes, _), do: bytes

  defp inside(<<"\n<", c, _::binary>> = bytes, %{text: []} = p, s, h)
       when c not in [?!, ??] and (c != ?/ or p.start == nil) do
    <<"\n", rest::binary>> = bytes
    inside(rest, %{p | line: p.line + 1}, s, h)
  end

  defp inside("\n" <> _ = bytes, %{text: []} = p, s, h) do
    case next_line(bytes) do
      <<"<", c, _::binary>> = rest when c not in [?!, ??] and (c != ?/ or p.start == nil) ->
        inside(rest, %{p | line: p.line + 1}, s, h)

      _ ->
        token(Scanner.next(bytes, p.line), p, s, h)
    end
  end

  defp inside(
         <<"</", bytes::binary>> = all,
         %{start: nil, text: [], stack: [{raw, _} | tail]} = p,
         s,
         h
       ) do
    n = byte_size(raw)

    case bytes do
      <<^raw::binary-size(^n), ">", rest::binary>> when n + 3 <= @limit ->
        {rest, %{p | stack: tail, phase: if(tail == [], do: :done, else: :body)},
         h.(:end, p.line, s)}

      _ ->
        token(Scanner.next(all, p.line), p, s, h)
    end
  end

  # Commit the parent transition before scanning the child. A lexical
  # failure in the first child must see the same context at any split.
  defp inside(<<"<", c, _::binary>> = bytes, p, s, h)
       when c not in [?!, ??, ?/] and (p.start != nil or p.text != []) do
    {p, s} = parent(p, s, h)
    {bytes, p, s}
  end

  defp inside(<<"<", c, _::binary>> = bytes, p, s, h) when c not in [?!, ??, ?/] do
    if length(p.stack) >= 64, do: invalid(p.line, "depth")
    [{_, scope} | _] = p.stack
    <<"<", tail::binary>> = bytes
    ns = Map.fetch!(scope, "")

    case leaf(tail) do
      {key, attrs, text, rest} ->
        {rest, p, h.({:leaf, ns, key, attrs, text, p.line}, p.line, s)}

      {:open, key, rest} ->
        case p.shortcut && p.shortcut.(ns, key, rest, p.line, s) do
          {tail, line, s} ->
            {tail, %{p | line: line}, s}

          _ ->
            {rest, %{p | stack: [{key, scope} | p.stack]}, h.({:start, ns, key, []}, p.line, s)}
        end

      :general ->
        token(Scanner.next(bytes, p.line), p, s, h)
    end
  end

  defp inside(bytes, p, s, h), do: token(Scanner.next(bytes, p.line), p, s, h)

  defp token({:more, carry}, p, s, _), do: {"", %{p | carry: carry}, s}

  defp token({:tag, "</" <> end_tag, rest}, %{stack: [{raw, _} | tail]} = p, s, h) do
    if byte_size(end_tag) + 2 > @limit, do: invalid(p.line, "end tag")
    {"", n} = close(end_tag, raw, p.line)
    text = content(p)

    s =
      case p.start do
        nil -> h.(:end, p.line, emit(text, p.line, s, h))
        {uri, key, attrs, line} -> h.({:leaf, uri, key, attrs, text, p.line}, line, s)
      end

    phase = if tail == [], do: :done, else: :body
    {rest, %{p | stack: tail, line: n, start: nil, text: [], size: 0, phase: phase}, s}
  end

  defp token({:tag, "<" <> tag, rest}, p, s, h) do
    if p.phase == :done, do: invalid(p.line, "trailing content")
    {p, s} = parent(p, s, h)
    if length(p.stack) >= 64, do: invalid(p.line, "depth")

    ns =
      case p.stack do
        [] -> Tag.root()
        [{_, scope} | _] -> scope
      end

    {raw, uri, key, attrs, scope, empty, "", n} = Tag.open(tag, p.line, ns)

    if empty do
      phase = if p.stack == [], do: :done, else: :body
      {rest, %{p | line: n, phase: phase}, h.({:leaf, uri, key, attrs, "", n}, p.line, s)}
    else
      {rest,
       %{
         p
         | stack: [{raw, scope} | p.stack],
           start: {uri, key, attrs, p.line},
           line: n,
           phase: :body
       }, s}
    end
  end

  defp token({:text, bytes, rest}, p, s, _) do
    text = decode(bytes, p.line, :text)
    {rest, append(p, text, lines(bytes, p.line)), s}
  end

  defp token({:cdata, "<![CDATA[" <> bytes, rest}, p, s, _) do
    if p.stack == [], do: invalid(p.line)
    {section, "", n} = take(bytes, "]]>", p.line)
    validate(section, p.line)
    {rest, append(p, section, n), s}
  end

  defp token({kind, bytes, rest}, p, s, _) do
    if byte_size(bytes) > @limit, do: invalid(p.line, "XML")

    {"", n} =
      case {kind, bytes, p.phase} do
        {:comment, "<!--" <> body, _} -> comment(body, p.line)
        {:pi, <<"<?xml", c, _::binary>>, :initial} when c in [9, 10, 32] -> declaration(bytes)
        {:pi, "<?" <> body, _} -> pi(body, p.line)
      end

    {rest, %{p | line: n, phase: if(p.phase == :initial, do: :prolog, else: p.phase)}, s}
  end

  defp parent(%{start: nil, text: []} = p, s, _), do: {p, s}

  defp parent(p, s, h) do
    s =
      case p.start do
        nil -> s
        {uri, key, attrs, line} -> h.({:start, uri, key, attrs}, line, s)
      end

    {%{p | start: nil, text: [], size: 0}, emit(content(p), p.line, s, h)}
  end

  defp content(%{text: []}), do: ""
  defp content(%{text: [one]}), do: one
  defp content(p), do: IO.iodata_to_binary(Enum.reverse(p.text))

  defp append(p, text, n) do
    size = p.size + byte_size(text)
    if size > @limit, do: invalid(p.line, "text")
    if text == "", do: %{p | line: n}, else: %{p | line: n, size: size, text: [text | p.text]}
  end

  defp declaration(<<"<?xml", c, _::binary>> = bytes) when c in [9, 10, 32] do
    <<"<?xml", rest::binary>> = bytes
    {decl, tail, line} = take(rest, "?>", 1)

    case Regex.run(@declaration, decl) do
      nil ->
        invalid(1)

      captures ->
        if String.upcase(Enum.at(captures, 3, ""), :ascii) not in ["", "UTF-8"],
          do: invalid(1, "encoding")

        {tail, line}
    end
  end

  defp comment(rest, line) do
    {body, tail, n} = take(rest, "--", line)
    validate(body, line)

    case tail do
      <<">", tail::binary>> -> {tail, n}
      "" -> invalid(n)
      _ -> invalid(line)
    end
  end

  defp pi(rest, line) do
    {body, tail, n} = take(rest, "?>", line)
    {target, data} = name(body, line)
    if String.downcase(target, :ascii) == "xml", do: invalid(line)

    case data do
      "" -> :ok
      <<c, _::binary>> when c in [9, 10, 32] -> validate(data, line)
      _ -> invalid(line)
    end

    {tail, n}
  end

  # Recognize the common simple-content production in one pass. Only
  # unprefixed names and literal ASCII need no expansion or normalization.
  def leaf(<<c, _::binary>> = bytes) when c in ?A..?Z or c in ?a..?z do
    n = word(bytes, 0)

    case bytes do
      <<tag::binary-size(^n), ">", rest::binary>> when n + 2 <= @limit ->
        case rest do
          <<"\n<", c, _::binary>> when c not in [?!, ??, ?/] ->
            {:open, tag, rest}

          "\n" <> _ ->
            case next_line(rest) do
              <<"<", c, _::binary>> when c not in [?!, ??, ?/] -> {:open, tag, rest}
              _ -> :general
            end

          <<"<", c, _::binary>> when c not in [?!, ??, ?/] ->
            {:open, tag, rest}

          _ ->
            value(rest, tag, [])
        end

      <<tag::binary-size(^n), " ", c, _::binary>> when c in ?a..?z ->
        <<_::binary-size(^n), " ", attr::binary>> = bytes
        k = word(attr, 0)

        with <<key::binary-size(^k), "=\"", v::binary>> when key != "xmlns" <- attr,
             len when len >= 0 and len + n + k + 6 <= @limit <- plain(v, 0),
             <<a::binary-size(^len), "\">", rest::binary>> <- v do
          value(rest, tag, [{{"", key}, a}])
        else
          _ -> :general
        end

      _ ->
        :general
    end
  end

  def leaf(_), do: :general

  defp word(<<c, rest::binary>>, n) when c in ?a..?z or c in ?A..?Z or c == ?_ or c in ?0..?9,
    do: word(rest, n + 1)

  defp word(_, n), do: n
  defp plain(<<"\">", _::binary>>, n), do: n

  defp plain(<<c, rest::binary>>, n) when c in 32..127 and c not in [?", ?&, ?<],
    do: plain(rest, n + 1)

  defp plain(_, _), do: -1

  defp value(bytes, tag, attrs) do
    size = byte_size(tag)

    case simple(bytes, 0) do
      n when n >= 0 and n <= @limit ->
        case bytes do
          <<text::binary-size(^n), "</", ^tag::binary-size(^size), ">", tail::binary>> ->
            {tag, attrs, text, tail}

          _ ->
            :general
        end

      _ ->
        :general
    end
  end

  defp emit("", _, state, _), do: state
  defp emit("\n", _, state, _), do: state
  defp emit(text, line, state, handler), do: handler.({:text, text}, line, state)

  defp close(bytes, raw, line) do
    size = byte_size(raw)

    case bytes do
      <<^raw::binary-size(^size), ">", rest::binary>> ->
        {rest, line}

      <<^raw::binary-size(^size), rest::binary>> ->
        case space(rest, line) do
          {<<">", rest::binary>>, n} -> {rest, n}
          {"", n} -> invalid(n)
          _ -> invalid(line)
        end

      _ ->
        invalid(line)
    end
  end

  defp simple(<<"<", _::binary>>, n), do: n

  defp simple(<<c, rest::binary>>, n) when c in 32..127 and c not in [?&, ?]],
    do: simple(rest, n + 1)

  defp simple(_, _), do: -1
end
