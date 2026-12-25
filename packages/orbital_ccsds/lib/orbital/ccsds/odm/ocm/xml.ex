defmodule Orbital.Ccsds.Ocm.Xml do
  @moduledoc false
  alias Orbital.Ccsds.{ParseError, Ocm.Builder, Ocm.Collector}
  @blocks for {k, t} <- Builder.sections(), k != :metadata, into: %{}, do: {t, k}
  @lines %{"traj" => "trajLine", "cov" => "covLine", "man" => "manLine"}
  def new(:ocm, v, n), do: Builder.version(%Builder{format: :xml}, v, n)
  def metadata(b, n), do: Builder.open(b, :metadata, n)

  def finish(b, n) do
    a = Builder.finish(b, n)
    if b.collect, do: Collector.finish(a), else: a
  end

  def container?(tag), do: tag in ["header", "metadata"] or is_map_key(@blocks, tag)
  def attribute?("USER_DEFINED", "parameter", "user"), do: true

  def attribute?(tag, "units", parent),
    do:
      container?(parent) and parent != "user" and
        tag not in ["COMMENT", "trajLine", "covLine", "manLine"]

  def attribute?(_, _, _), do: false

  def start(s, "data", tag, _, n) when is_map_key(@blocks, tag) do
    b = Builder.open(s.builder, @blocks[tag], n)
    %{s | builder: b, index: b.index}
  end

  def start(s, parent, tag, _, n) do
    unless container?(parent) and not container?(tag) and tag not in ~w(body segment data ocm),
      do: ParseError.fail(:unexpected_block, n, tag)

    s
  end

  def stop(s, "ocm", "header", _, n), do: %{s | builder: Builder.close(s.builder, :header, n)}

  def stop(s, "segment", "metadata", _, n),
    do: %{s | builder: Builder.close(s.builder, :metadata, n)}

  def stop(s, "data", tag, _, n),
    do: %{s | builder: Builder.close(s.builder, @blocks[tag], n), index: nil}

  def stop(s, _, "COMMENT", value, n), do: %{s | builder: Builder.comment(s.builder, value, n)}

  def stop(s, parent, tag, value, n)
      when parent in ~w(header metadata) or is_map_key(@blocks, parent) do
    b =
      cond do
        @lines[parent] == tag ->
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

  def stop(s, _, _, _, _), do: s
end
