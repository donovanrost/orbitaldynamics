defmodule Orbital.Ccsds.Ndm.Comprehensive.Xml do
  @moduledoc false
  alias Orbital.Ccsds.{ParseError, Ndm.Comprehensive.Builder, Ndm.Comprehensive.Collector}
  @lines %{"traj" => "trajLine", "cov" => "covLine", "man" => "manLine", "att" => "attLine"}
  def new(spec, v, n), do: Builder.version(%{Builder.new(spec) | format: :xml}, v, n)
  def metadata(b, n), do: Builder.open(b, :metadata, n)

  def finish(b, n) do
    a = Builder.finish(b, n)
    if b.collect, do: Collector.finish(a), else: a
  end

  def container?(tag),
    do:
      tag in ["header", "metadata"] or tag in ~w(traj phys cov man pert od user att ad sensorData)

  def attribute?("USER_DEFINED", "parameter", "user"), do: true

  def attribute?(tag, "units", parent),
    do:
      container?(parent) and parent != "user" and
        tag not in ["COMMENT", "attLine", "trajLine", "covLine", "manLine"]

  def attribute?(_, _, _), do: false

  def start(s, "data", tag, _, n) do
    kind =
      Enum.find_value(tl(s.builder.spec.sections), fn {k, t} -> if t == tag, do: k end) ||
        ParseError.fail(:unexpected_block, n, tag)

    b = Builder.open(s.builder, kind, n)
    %{s | builder: b, index: b.index}
  end

  def start(s, "ad", "sensorData", _, n), do: %{s | builder: Builder.open(s.builder, :sensor, n)}

  def start(s, parent, tag, _, n) do
    unless container?(parent) and not container?(tag) and tag not in ~w(body segment data ocm acm),
      do: ParseError.fail(:unexpected_block, n, tag)

    s
  end

  def stop(s, _, "header", _, n), do: %{s | builder: Builder.close(s.builder, :header, n)}

  def stop(s, "segment", "metadata", _, n),
    do: %{s | builder: Builder.close(s.builder, :metadata, n)}

  def stop(s, "data", _tag, _, n),
    do: %{s | builder: Builder.close(s.builder, s.builder.kind, n), index: nil}

  def stop(s, "ad", "sensorData", _, n), do: %{s | builder: Builder.close(s.builder, :sensor, n)}
  def stop(s, _, "COMMENT", value, n), do: %{s | builder: Builder.comment(s.builder, value, n)}

  def stop(s, parent, tag, value, n)
      when parent in ~w(header metadata) or
             parent in ~w(traj phys cov man pert od user att ad sensorData) do
    b =
      cond do
        @lines[parent] == tag and s.builder.kind in s.builder.spec.histories ->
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
