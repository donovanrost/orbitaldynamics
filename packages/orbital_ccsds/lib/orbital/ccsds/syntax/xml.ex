defmodule Orbital.Ccsds.Syntax.Xml do
  @moduledoc false
  import Orbital.Ccsds.Syntax.Xml.Lexical
  alias Orbital.Ccsds.Syntax.Xml.Tag

  @limit 1_048_576
  @declaration ~r/\A[ \t\n]+version[ \t\n]*=[ \t\n]*(["'])1\.0\1(?:[ \t\n]+encoding[ \t\n]*=[ \t\n]*(["'])([a-zA-Z][a-zA-Z0-9._-]*)\2)?(?:[ \t\n]+standalone[ \t\n]*=[ \t\n]*(["'])(?:yes|no)\4)?[ \t\n]*\z/

  # The unconsumed suffix and its line travel together. Only open ancestors
  # retain namespace scopes. The consumer never needs to buffer a document.
  def reduce(bytes, state, handler) do
    bytes =
      case bytes do
        <<"\uFEFF", rest::binary>> -> rest
        _ -> bytes
      end

    bytes =
      if :binary.match(bytes, "\r") == :nomatch,
        do: bytes,
        else: :binary.replace(bytes, ["\r\n", "\r"], "\n", [:global])

    {bytes, line} = declaration(bytes)

    case misc(bytes, line) do
      {<<"<", rest::binary>>, line} ->
        {tail, next, result} = element(rest, line, Tag.root(), 1, state, handler)

        case misc(tail, next) do
          {"", _} -> result
          {_, n} -> invalid(n, "trailing content")
        end

      {_, n} ->
        invalid(n)
    end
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

  defp declaration(bytes), do: {bytes, 1}

  defp misc(bytes, line) do
    case space(bytes, line) do
      {<<"<!--", rest::binary>>, n} ->
        {tail, l} = comment(rest, n)
        misc(tail, l)

      {<<"<?", rest::binary>>, n} ->
        {tail, l} = pi(rest, n)
        misc(tail, l)

      pair ->
        pair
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

  defp element(bytes, line, ns, depth, state, handler) do
    {raw, uri, key, attrs, scope, empty, rest, n} = Tag.open(bytes, line, ns)

    if empty do
      {rest, n, handler.({:leaf, uri, key, attrs, "", n}, line, state)}
    else
      {text, tail, next} = content(rest, n, <<>>)

      case tail do
        <<"</", rest::binary>> ->
          {rest, l} = close(rest, raw, next)
          {rest, l, handler.({:leaf, uri, key, attrs, text, next}, line, state)}

        _ ->
          state = handler.({:start, uri, key, attrs}, line, state)
          children(tail, next, raw, scope, depth, emit(text, n, state, handler), handler)
      end
    end
  end

  defp children(<<"</", rest::binary>>, line, raw, _, _, state, handler) do
    {tail, n} = close(rest, raw, line)
    {tail, n, handler.(:end, line, state)}
  end

  defp children(<<"<", rest::binary>>, line, raw, scope, depth, state, handler) do
    if depth >= 64, do: invalid(line, "depth")

    case leaf(rest) do
      {tag, attrs, text, tail} ->
        state = handler.({:leaf, Map.fetch!(scope, ""), tag, attrs, text, line}, line, state)
        after_child(tail, line, raw, scope, depth, state, handler)

      :general ->
        {rest, n, state} = element(rest, line, scope, depth + 1, state, handler)
        after_child(rest, n, raw, scope, depth, state, handler)
    end
  end

  defp after_child(<<"\n<", c, _::binary>> = rest, line, raw, scope, depth, state, handler)
       when c not in [?!, ??] do
    <<"\n", tail::binary>> = rest
    children(tail, line + 1, raw, scope, depth, state, handler)
  end

  defp after_child(rest, n, raw, scope, depth, state, handler) do
    {text, tail, next} = content(rest, n, <<>>)
    children(tail, next, raw, scope, depth, emit(text, n, state, handler), handler)
  end

  # Recognize the common simple-content production in one pass. Only
  # unprefixed names and literal ASCII need no expansion or normalization.
  defp leaf(<<c, _::binary>> = bytes) when c in ?A..?Z or c in ?a..?z do
    n = word(bytes, 0)

    case bytes do
      <<tag::binary-size(^n), ">", rest::binary>> when n + 2 <= @limit ->
        value(rest, tag, [])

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

  defp leaf(_), do: :general

  defp word(<<c, rest::binary>>, n) when c in ?a..?z or c in ?A..?Z or c == ?_,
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

  # Join split simple content before dispatch, preserving raw COMMENT spacing.
  defp content(bytes, line, acc) do
    {text, tail, n} = text(bytes, line)
    if byte_size(acc) + byte_size(text) > @limit, do: invalid(line, "text")
    acc = if acc == "", do: text, else: acc <> text

    case tail do
      <<"<!--", rest::binary>> ->
        {rest, l} = comment(rest, n)
        content(rest, l, acc)

      <<"<?", rest::binary>> ->
        {rest, l} = pi(rest, n)
        content(rest, l, acc)

      <<"<![CDATA[", rest::binary>> ->
        {section, rest, l} = take(rest, "]]>", n)
        if byte_size(acc) + byte_size(section) > @limit, do: invalid(n, "text")
        validate(section, n)
        content(rest, l, acc <> section)

      _ ->
        {acc, tail, n}
    end
  end

  defp text(<<"<", _::binary>> = bytes, line), do: {"", bytes, line}

  defp text(<<"\n<", _::binary>> = bytes, line),
    do: {"\n", binary_part(bytes, 1, byte_size(bytes) - 1), line + 1}

  defp text(bytes, line) do
    case simple(bytes, 0) do
      n when n > @limit ->
        invalid(line, "text")

      n when n >= 0 ->
        <<value::binary-size(^n), rest::binary>> = bytes
        {value, rest, line}

      _ ->
        case :binary.match(bytes, "<") do
          {n, _} when n > @limit ->
            invalid(line, "text")

          {n, _} ->
            <<value::binary-size(^n), rest::binary>> = bytes
            {decode(value, line, :text), rest, lines(value, line)}

          :nomatch ->
            invalid(lines(bytes, line))
        end
    end
  end

  defp simple(<<"<", _::binary>>, n), do: n

  defp simple(<<c, rest::binary>>, n) when c in 32..127 and c not in [?&, ?]],
    do: simple(rest, n + 1)

  defp simple(_, _), do: -1
end
