defmodule Orbital.Workspace.Rename.Engine do
  @moduledoc """
  The per-file rewrite behind `mix orbital.rename`.

  A rename map is a list of `{"Old.Prefix", "New.Prefix"}` tuples. A mapping renames the module
  with exactly that name and every module beneath it (`Old.Prefix.Sub` becomes
  `New.Prefix.Sub`). Matching is by whole name segments, so `OrbitalDynamics.Foo` never touches
  `OrbitalDynamics.FooBar`. When several prefixes match, the longest wins. A name is renamed
  once, never chained through two mappings.

  ## What is rewritten (Elixir sources)

    * `defmodule` names, including nested modules (kept relative when possible);
    * every fully qualified module reference in code: remote calls, `%Mod{}` structs, `&Mod.fun/1`
      captures, typespecs, `@behaviour`, `use`, `import`, `require`;
    * `alias Old.Mod`, `alias Old.Mod, as: Short`, and `alias Old.{A, B.C}`. When a rename changes
      the last name segment of an aliased module, `, as: OldShort` is added so short references
      keep working; a multi-alias whose members no longer share a prefix is split into one
      `alias` per module;
    * short references through an alias (`Mod.Sub` after `alias Old.Mod`) when `Mod.Sub` is
      renamed differently from `Mod`; they become fully qualified;
    * module names in comments and in `@moduledoc`/`@doc`/`@typedoc` strings.

  String literals elsewhere are never rewritten. A string equal to a renamed module name
  (`"Old.Mod"`, `"Elixir.Old.Mod"`) is listed as `:exact`; one that merely contains one is
  listed as `:embedded`.

  Alias tracking is per file and sequential (it does not model lexical scope), which is exact
  for the usual one-alias-block-per-module layout and conservative otherwise.
  """

  alias Orbital.Workspace.Rename.Scanner

  @token ~r/(?<![\w.@:])(alias\s+)?((?:Elixir\.)?[A-Z][A-Za-z0-9_]*(?:\.[A-Z][A-Za-z0-9_]*)*)(?:\.\{([^}]*)\})?/

  @type map_t :: %{prefixes: %{[String.t()] => [String.t()]}, heads: [String.t()]}

  @type result :: %{
          output: binary(),
          refs: non_neg_integer(),
          aliases: non_neg_integer(),
          defs: [{String.t(), String.t()}],
          primary: {String.t(), String.t()} | nil,
          strings: [%{line: pos_integer(), kind: :exact | :embedded, text: String.t()}],
          warnings: [String.t()]
        }

  @doc "Builds a lookup structure from `{old, new}` tuples. Raises on conflicts."
  @spec build_map([{String.t(), String.t()}]) :: map_t()
  def build_map(entries) do
    prefixes =
      Enum.reduce(entries, %{}, fn
        {old, new}, acc when is_binary(old) and is_binary(new) ->
          validate_name!(old)
          validate_name!(new)
          key = String.split(old, ".")
          new_segments = String.split(new, ".")

          case Map.fetch(acc, key) do
            {:ok, other} when other != new_segments ->
              raise Mix.Error,
                message: "conflicting mappings for #{old}: #{Enum.join(other, ".")} and #{new}"

            _ ->
              Map.put(acc, key, new_segments)
          end

        other, _acc ->
          raise Mix.Error,
            message:
              "rename map entries must be {\"Old\", \"New\"} strings, got #{inspect(other)}"
      end)

    heads = prefixes |> Map.keys() |> Enum.map(&hd/1) |> Enum.uniq() |> Enum.sort()
    %{prefixes: prefixes, heads: heads}
  end

  defp validate_name!(name) do
    unless name =~ ~r/\A[A-Z][A-Za-z0-9_]*(\.[A-Z][A-Za-z0-9_]*)*\z/,
      do: raise(Mix.Error, message: "not a module name: #{inspect(name)}")
  end

  @doc """
  Maps a module name (without `Elixir.`) by longest matching prefix.

      iex> map = Orbital.Workspace.Rename.Engine.build_map([{"A.Foo", "B.Foo"}])
      iex> Orbital.Workspace.Rename.Engine.map_name(map, "A.Foo.Bar")
      "B.Foo.Bar"
      iex> Orbital.Workspace.Rename.Engine.map_name(map, "A.FooBar")
      "A.FooBar"
  """
  @spec map_name(map_t(), String.t()) :: String.t()
  def map_name(%{prefixes: prefixes}, name) do
    segments = String.split(name, ".")

    result =
      Enum.find_value(length(segments)..1//-1, fn count ->
        {prefix, rest} = Enum.split(segments, count)

        case Map.fetch(prefixes, prefix) do
          {:ok, new} -> new ++ rest
          :error -> nil
        end
      end)

    if result, do: Enum.join(result, "."), else: name
  end

  @doc "True when `source` mentions the first segment of any renamed prefix (a cheap prefilter)."
  @spec relevant?(map_t(), binary()) :: boolean()
  def relevant?(%{heads: heads}, source), do: :binary.match(source, heads) != :nomatch

  @doc """
  Rewrites `source`. `kind` is `:elixir` (full treatment), `:text` (module names are rewritten
  wherever they appear, as in Markdown) or `:list_only` (nothing is rewritten; changed names
  are listed).
  """
  @spec rewrite(binary(), :elixir | :text | :list_only, map_t()) :: result()
  def rewrite(source, kind, map)

  def rewrite(source, :elixir, map) do
    segments = Scanner.scan(source)
    matches = Regex.scan(@token, source, return: :index)

    state = %{
      source: source,
      map: map,
      aliases: %{},
      stack: [],
      edits: [],
      refs: 0,
      aliases_changed: 0,
      defs: [],
      primary: nil,
      strings: [],
      warnings: []
    }

    state = walk(matches, segments, state)
    finish(state)
  end

  def rewrite(source, :text, map) do
    edits =
      for [_whole, _kw, {ts, tl} | _rest] <- Regex.scan(@token, source, return: :index),
          edit = plain_edit(source, ts, tl, map),
          edit != nil,
          do: edit

    %{empty_result(source) | output: apply_edits(source, edits), refs: length(edits)}
  end

  def rewrite(source, :list_only, map) do
    strings =
      for [_whole, _kw, {ts, tl} | _] <- Regex.scan(@token, source, return: :index),
          tl > 0,
          name = binary_part(source, ts, tl),
          map_name(map, strip_elixir(name)) != strip_elixir(name),
          do: %{line: line_of(source, ts), kind: :embedded, text: name}

    %{empty_result(source) | strings: strings}
  end

  defp empty_result(source),
    do: %{
      output: source,
      refs: 0,
      aliases: 0,
      defs: [],
      primary: nil,
      strings: [],
      warnings: []
    }

  defp finish(state) do
    %{
      output: apply_edits(state.source, state.edits),
      refs: state.refs,
      aliases: state.aliases_changed,
      defs: Enum.reverse(state.defs),
      primary: state.primary,
      strings: Enum.reverse(state.strings),
      warnings: Enum.reverse(state.warnings)
    }
  end

  defp apply_edits(source, []), do: source

  defp apply_edits(source, edits) do
    {parts, position} =
      edits
      |> Enum.sort_by(&elem(&1, 0))
      |> Enum.reduce({[], 0}, fn {start, len, text}, {parts, position} ->
        {[text, binary_part(source, position, start - position) | parts], start + len}
      end)

    [binary_part(source, position, byte_size(source) - position) | parts]
    |> Enum.reverse()
    |> IO.iodata_to_binary()
  end

  # Walks matches against segments, both in source order.
  defp walk([], _segments, state), do: state

  defp walk([match | rest] = matches, segments, state) do
    [{start, _len} | groups] = match
    {ts, _tl} = Enum.at(groups, 1)
    at = min(start, ts)

    case segments do
      [] ->
        state

      [{_type, _from, stop} | more] when stop <= at ->
        walk(matches, more, state)

      [{type, from, _stop} | _more] ->
        state = handle(type, from, match, state)
        walk(rest, segments, state)
    end
  end

  defp handle(:comment, _from, [_whole, _kw, {ts, tl} | _], state), do: plain(state, ts, tl)

  defp handle(:string, from, [_whole, _kw, {ts, tl} | _], state) do
    if doc_string?(state.source, from) do
      plain(state, ts, tl)
    else
      list_string(state, from, ts, tl)
    end
  end

  defp handle(:code, _from, match, state) do
    [{start, len}, kw, {ts, tl} = token_range | rest] = match
    token = binary_part(state.source, ts, tl)
    {elixir?, name} = split_elixir(token)

    cond do
      elem(kw, 0) >= 0 and rest != [] and elem(hd(rest), 0) >= 0 ->
        multi_alias(
          state,
          start,
          len,
          name,
          elixir?,
          binary_part(state.source, elem(hd(rest), 0), elem(hd(rest), 1))
        )

      elem(kw, 0) >= 0 ->
        single_alias(state, token_range, name, elixir?)

      defmodule?(state.source, ts) ->
        defmodule(state, ts, tl, name)

      true ->
        reference(state, ts, tl, name, elixir?)
    end
  end

  # ---- plain rewrites (comments, docs) ----

  defp plain(state, ts, tl) do
    case plain_edit(state.source, ts, tl, state.map) do
      nil -> state
      edit -> %{state | edits: [edit | state.edits], refs: state.refs + 1}
    end
  end

  defp plain_edit(source, ts, tl, map) do
    {elixir?, name} = split_elixir(binary_part(source, ts, tl))
    new = map_name(map, name)
    if new == name, do: nil, else: {ts, tl, join_elixir(elixir?, new)}
  end

  defp doc_string?(source, from) do
    window_start = max(0, from - 40)
    window = binary_part(source, window_start, from - window_start)
    Regex.match?(~r/@(?:moduledoc|doc|typedoc)\s+\z/, window)
  end

  defp list_string(state, from, ts, tl) do
    {elixir?, name} = split_elixir(binary_part(state.source, ts, tl))

    if map_name(state.map, name) == name do
      state
    else
      exact? = exact_string?(state.source, from, ts, tl)

      entry = %{
        line: line_of(state.source, ts),
        kind: if(exact?, do: :exact, else: :embedded),
        text: join_elixir(elixir?, name)
      }

      %{state | strings: [entry | state.strings]}
    end
  end

  # The string segment is just the (quoted) name when only quotes surround the token.
  defp exact_string?(source, from, ts, tl) do
    before = binary_part(source, from, ts - from)
    after_start = ts + tl
    stop = min(after_start + 2, byte_size(source))
    after_text = binary_part(source, after_start, stop - after_start)

    Regex.match?(~r/\A(?:~[a-zA-Z])?["':]*(?:Elixir\.)?\z/, before) and
      Regex.match?(~r/\A["']/, after_text)
  end

  # ---- code ----

  defp reference(state, ts, tl, name, elixir?) do
    {new_text, state} = reference_text(state, name, elixir?)
    edit(state, ts, tl, new_text, &%{&1 | refs: &1.refs + 1})
  end

  # Returns the replacement text for a reference, or nil when the text can stay.
  defp reference_text(state, name, elixir?) do
    {head, rest} = split_head(name)

    case not elixir? && Map.fetch(state.aliases, head) do
      {:ok, target} ->
        resolved = target <> rest
        expected = map_name(state.map, target) <> rest
        new = map_name(state.map, resolved)
        {if(new == expected, do: nil, else: new), state}

      _no_alias ->
        new = map_name(state.map, name)
        {if(new == name, do: nil, else: join_elixir(elixir?, new)), state}
    end
  end

  defp edit(state, _ts, _tl, nil, _count), do: state

  defp edit(state, ts, tl, text, count),
    do: count.(%{state | edits: [{ts, tl, text} | state.edits]})

  defp single_alias(state, {ts, tl}, name, elixir?) do
    {head, rest} = split_head(name)

    resolved =
      case not elixir? && Map.fetch(state.aliases, head) do
        {:ok, target} -> target <> rest
        _no_alias -> name
      end

    after_text = binary_part(state.source, ts + tl, min(80, byte_size(state.source) - ts - tl))

    explicit_as =
      with [_, as] <- Regex.run(~r/\A\s*,\s*as:\s*([A-Z][A-Za-z0-9_]*)/, after_text), do: as

    explicit_as = if is_binary(explicit_as), do: explicit_as, else: nil

    short = explicit_as || last_segment(resolved)
    {text, state} = reference_text(state, name, elixir?)
    effective = text || effective_name(state, name, elixir?, resolved)

    text =
      if is_nil(explicit_as) and last_segment(effective) != short,
        do: strip_elixir(text || name) <> ", as: " <> short,
        else: text

    state = %{state | aliases: Map.put(state.aliases, short, resolved)}

    case text do
      nil ->
        state

      text ->
        %{
          state
          | edits: [{ts, tl, text} | state.edits],
            aliases_changed: state.aliases_changed + 1
        }
    end
  end

  # What a reference left unchanged evaluates to after the rename.
  defp effective_name(state, name, elixir?, resolved) do
    {head, rest} = split_head(name)

    case not elixir? && Map.fetch(state.aliases, head) do
      {:ok, target} -> map_name(state.map, target) <> rest
      _no_alias -> map_name(state.map, resolved)
    end
  end

  defp multi_alias(state, start, len, parent, elixir?, items_text) do
    items =
      items_text
      |> String.split(",", trim: true)
      |> Enum.map(&String.trim/1)
      |> Enum.reject(&(&1 == ""))

    {head, rest} = split_head(parent)

    {resolved_parent, parent_effective} =
      case not elixir? && Map.fetch(state.aliases, head) do
        {:ok, target} -> {target <> rest, map_name(state.map, target) <> rest}
        _no_alias -> {parent, nil}
      end

    olds = Enum.map(items, &(resolved_parent <> "." <> &1))
    news = Enum.map(olds, &map_name(state.map, &1))

    # What the text evaluates to after the rename if left as it is.
    expected = Enum.map(items, &((parent_effective || parent) <> "." <> &1))

    state =
      Enum.zip(items, olds)
      |> Enum.reduce(state, fn {item, old}, state ->
        %{state | aliases: Map.put(state.aliases, last_segment(item), old)}
      end)

    cond do
      news == expected ->
        state

      true ->
        indent = line_indent(state.source, start)
        text = multi_alias_text(items, olds, news, indent)

        %{
          state
          | edits: [{start, len, text} | state.edits],
            aliases_changed: state.aliases_changed + length(items)
        }
    end
  end

  defp multi_alias_text(items, olds, news, indent) do
    same_shorts? =
      Enum.all?(Enum.zip(olds, news), fn {o, n} -> last_segment(o) == last_segment(n) end)

    split = Enum.map(news, &String.split(&1, "."))
    common = common_prefix(split)

    if same_shorts? and common != [] do
      relative =
        split
        |> Enum.map(fn segments -> segments |> Enum.drop(length(common)) |> Enum.join(".") end)

      "alias #{Enum.join(common, ".")}.{#{Enum.join(relative, ", ")}}"
    else
      Enum.zip([items, olds, news])
      |> Enum.map_join("\n" <> indent, fn {item, old, new} ->
        short = last_segment(item)

        if last_segment(new) == last_segment(old),
          do: "alias #{new}",
          else: "alias #{new}, as: #{short}"
      end)
    end
  end

  # Longest shared prefix of segment lists, leaving at least one segment in each.
  defp common_prefix([first | _] = lists) do
    limit = lists |> Enum.map(&length/1) |> Enum.min() |> Kernel.-(1)

    first
    |> Enum.take(limit)
    |> Enum.with_index()
    |> Enum.take_while(fn {segment, index} ->
      Enum.all?(lists, &(Enum.at(&1, index) == segment))
    end)
    |> Enum.map(&elem(&1, 0))
  end

  defp defmodule?(source, ts) do
    window_start = max(0, ts - 30)
    window = binary_part(source, window_start, ts - window_start)
    Regex.match?(~r/(?<![\w.])defmodule\s+\z/, window)
  end

  defp defmodule(state, ts, tl, name) do
    indent = String.length(line_indent(state.source, ts))
    stack = Enum.drop_while(state.stack, fn %{indent: i} -> i >= indent end)

    case stack do
      [] ->
        new = map_name(state.map, name)
        state = if indent == 0, do: %{state | aliases: %{}}, else: state
        state = put_def(state, name, new, indent == 0)
        state = %{state | stack: [%{indent: indent, old: name, new: new}]}
        edit(state, ts, tl, if(new == name, do: nil, else: new), &%{&1 | refs: &1.refs + 1})

      [parent | _] ->
        old = parent.old <> "." <> name
        new = map_name(state.map, old)
        prefix = parent.new <> "."

        {text, state} =
          cond do
            new == prefix <> name ->
              {nil, state}

            String.starts_with?(new, prefix) ->
              {String.replace_prefix(new, prefix, ""), state}

            true ->
              {nil,
               %{
                 state
                 | warnings: [
                     "line #{line_of(state.source, ts)}: nested module #{old} is renamed to #{new}, " <>
                       "outside its parent #{parent.new}; hoist it by hand"
                     | state.warnings
                   ]
               }}
          end

        {head, _rest} = split_head(name)
        aliases = Map.put(state.aliases, head, parent.old <> "." <> head)
        state = put_def(%{state | aliases: aliases}, old, new, false)
        state = %{state | stack: [%{indent: indent, old: old, new: new} | stack]}
        edit(state, ts, tl, text, &%{&1 | refs: &1.refs + 1})
    end
  end

  defp put_def(state, old, new, top_level?) do
    primary = if top_level? and is_nil(state.primary), do: {old, new}, else: state.primary
    %{state | defs: [{old, new} | state.defs], primary: primary}
  end

  # ---- helpers ----

  defp split_elixir("Elixir." <> rest), do: {true, rest}
  defp split_elixir(name), do: {false, name}

  defp join_elixir(true, name), do: "Elixir." <> name
  defp join_elixir(false, name), do: name

  defp strip_elixir("Elixir." <> rest), do: rest
  defp strip_elixir(name), do: name

  defp split_head(name) do
    case String.split(name, ".", parts: 2) do
      [head, rest] -> {head, "." <> rest}
      [head] -> {head, ""}
    end
  end

  defp last_segment(name), do: name |> String.split(".") |> List.last()

  defp line_indent(source, at) do
    line_start =
      case :binary.matches(binary_part(source, 0, at), "\n") do
        [] -> 0
        matches -> matches |> List.last() |> then(fn {pos, _} -> pos + 1 end)
      end

    line = binary_part(source, line_start, at - line_start)
    [indent] = Regex.run(~r/\A[ \t]*/, line)
    indent
  end

  defp line_of(source, at) do
    source |> binary_part(0, at) |> :binary.matches("\n") |> length() |> Kernel.+(1)
  end
end
