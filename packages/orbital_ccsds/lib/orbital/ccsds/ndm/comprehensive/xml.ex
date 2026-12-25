defmodule Orbital.Ccsds.Ndm.Comprehensive.Xml do
  @moduledoc false
  alias Orbital.Ccsds.{ParseError, Ndm.Comprehensive.Builder, Ndm.Comprehensive.Collector}
  def new(spec, v, n), do: Builder.version(%{Builder.new(spec) | format: :xml}, v, n)
  def metadata(b, n), do: Builder.open(b, :metadata, n)

  def finish(b, n) do
    a = Builder.finish(b, n)
    if b.collect, do: Collector.finish(a), else: a
  end

  def start(s, "data", tag, _, n) do
    kind =
      Enum.find_value(tl(s.builder.spec.sections), fn {k, t} -> if t == tag, do: k end) ||
        ParseError.fail(:unexpected_block, n, tag)

    b = Builder.open(s.builder, kind, n)
    %{s | builder: b, index: b.index}
  end

  def start(s, parent, tag, _, n) do
    b = s.builder

    case b.spec.children[b.kind] do
      %{xml: ^tag, kind: child} ->
        unless b.spec.sections[b.kind] == parent, do: ParseError.fail(:unexpected_block, n, tag)
        %{s | builder: Builder.open(b, child, n)}

      _ ->
        unless s.family.container?(parent) and not s.family.container?(tag) and
                 tag not in ~w(body segment data) and not is_map_key(s.families, tag),
               do: ParseError.fail(:unexpected_block, n, tag)

        s
    end
  end

  def stop(s, _, "header", _, n), do: %{s | builder: Builder.close(s.builder, :header, n)}

  def stop(s, "segment", "metadata", _, n),
    do: %{s | builder: Builder.close(s.builder, :metadata, n)}

  def stop(s, "data", _tag, _, n),
    do: %{s | builder: Builder.close(s.builder, s.builder.kind, n), index: nil}

  def stop(%{builder: %{parent: {_, _, _, %{xml: tag}}}} = s, _, tag, _, n),
    do: %{s | builder: Builder.close(s.builder, s.builder.kind, n)}

  def stop(s, _, "COMMENT", value, n), do: %{s | builder: Builder.comment(s.builder, value, n)}
  def stop(s, _, tag, _, _) when tag in ~w(body segment data), do: s

  def stop(s, parent, tag, value, n) do
    b =
      cond do
        s.builder.spec.lines[parent] == tag ->
          Builder.line(s.builder, value, n)

        parent == "user" and tag == "USER_DEFINED" ->
          Builder.field(s.builder, "USER_DEFINED_" <> (s.attr["parameter"] || ""), value, nil, n)

        parent == "user" ->
          ParseError.fail(:unknown_keyword, n, tag)

        true ->
          Builder.field(s.builder, tag, value, s.attr["units"], n)
      end

    %{s | builder: b}
  end
end
