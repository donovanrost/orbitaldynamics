defmodule Orbital.Ccsds.Adm.Xml do
  @moduledoc false
  alias Orbital.Ccsds.{Adm.Builder, Adm.Fields, Adm.Layout, ParseError}
  defdelegate new(type, version, line), to: Builder
  defdelegate metadata(builder, line), to: Builder
  defdelegate finish(builder, line), to: Builder
  defdelegate container?(key), to: Layout

  def attribute?(tag, "units", _),
    do: Fields.unit(tag) != nil or tag in ~w(rotation1 rotation2 rotation3)

  def attribute?(tag, key, parent),
    do:
      tag in ~w(rotation1 rotation2 rotation3) and
        {key, parent} in [{"angle", "rotationAngles"}, {"rate", "rotationRates"}]

  def start(%{row: %{nodes: nodes}} = s, _, k, attrs, _),
    do: %{s | row: %{nodes: [{k, attrs, []} | nodes]}}

  def start(s, parent, "COMMENT", _, _) when parent in ~w(header metadata data), do: s

  def start(s, parent, k, _, line) when parent in ~w(header metadata) do
    b = s.builder

    keys =
      if parent == "header",
        do: Fields.header(b.version),
        else: Fields.metadata(b.type, b.version)

    unless k in keys, do: ParseError.fail(:unknown_keyword, line, k)
    s
  end

  def start(%{builder: %{type: :apm, version: "2.0"}} = s, "data", "EPOCH", _, _), do: s

  def start(s, "data", k, attrs, line) do
    b = s.builder

    unless (b.type == :aem and k == "attitudeState") or
             (b.type == :apm and k in Map.values(Layout.blocks(b.version))),
           do: ParseError.fail(:unexpected_block, line, k)

    %{s | row: %{nodes: [{k, attrs, []}]}}
  end

  def start(_, _, k, _, line), do: ParseError.fail(:unexpected_block, line, k)

  def stop(%{row: %{nodes: [{k, attrs, children} | rest]}} = s, _, k, text, line) do
    content = if container?(k), do: Enum.reverse(children), else: text
    if !container?(k) and children != [], do: ParseError.fail(:unexpected_block, line, k)

    case rest do
      [{parent, a, cs} | tail] ->
        %{s | row: %{nodes: [{parent, a, [{k, attrs, content} | cs]} | tail]}}

      [] ->
        %{s | builder: record(s.builder, k, content, line), row: %{}}
    end
  end

  def stop(s, _, "COMMENT", v, line), do: %{s | builder: Builder.comment(s.builder, v, line)}

  def stop(s, parent, k, v, line) when parent in ~w(header metadata),
    do: %{s | builder: Builder.field(s.builder, k, v, line)}

  def stop(s, "segment", "metadata", _, line),
    do: %{s | builder: s.builder |> Builder.close_meta(line) |> Builder.data(line)}

  def stop(s, "segment", "data", _, line), do: %{s | builder: Builder.close_data(s.builder, line)}
  def stop(s, "data", "EPOCH", v, line), do: %{s | builder: Builder.epoch(s.builder, v, line)}
  def stop(s, _, _, _, _), do: s

  defp record(%{type: :aem} = b, "attitudeState", [{tag, _, children}], line) do
    type = b.segment.metadata["ATTITUDE_TYPE"]

    unless tag == Layout.row_tag(type, b.version),
      do: ParseError.fail(:unexpected_block, line, tag)

    case Layout.flatten(children, b.version, type, line) do
      [{"EPOCH", epoch} | pairs] ->
        values = take_values(b.columns, pairs, b.version, line)
        Builder.row(b, epoch, values, line)

      _ ->
        ParseError.fail(:missing_keyword, line, "EPOCH")
    end
  end

  defp record(%{type: :apm} = b, tag, children, line) do
    {type, _} = Enum.find(Layout.blocks(b.version), fn {_, xml} -> xml == tag end)
    {comments, children} = Enum.split_while(children, fn {k, _, _} -> k == "COMMENT" end)

    {b, children} =
      case {b.version, type, children} do
        {"1.0", "QUAT", [{"EPOCH", _, v} | tail]} -> {Builder.epoch(b, v, line), tail}
        {"1.0", "QUAT", _} -> ParseError.fail(:missing_keyword, line, "EPOCH")
        _ -> {b, children}
      end

    b = Builder.open(b, type, line)
    b = Enum.reduce(comments, b, fn {_, _, v}, acc -> Builder.comment(acc, v, line) end)

    b =
      Enum.reduce(Layout.flatten(children, b.version, type, line), b, fn {k, v}, acc ->
        Builder.member(acc, k, v, nil, line)
      end)

    Builder.close_block(b, type, line)
  end

  defp record(_, k, _, line), do: ParseError.fail(:invalid_block, line, k)

  defp take_values([key | keys], [{key, value} | pairs], v, line),
    do: [value | take_values(keys, pairs, v, line)]

  defp take_values([], [], _, _), do: []
  # Only the legacy quaternion wrappers use xsd:all.
  defp take_values([k | ks], pairs, "1.0", line)
       when k in ~w(QC Q1 Q2 Q3 QC_DOT Q1_DOT Q2_DOT Q3_DOT) do
    case List.keytake(pairs, k, 0) do
      {{_, v}, tail} -> [v | take_values(ks, tail, "1.0", line)]
      nil -> ParseError.fail(:missing_keyword, line, k)
    end
  end

  defp take_values(_, _, _, line), do: ParseError.fail(:invalid_row, line, "attitudeState")
end
