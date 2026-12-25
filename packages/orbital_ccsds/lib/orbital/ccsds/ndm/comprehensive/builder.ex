defmodule Orbital.Ccsds.Ndm.Comprehensive.Builder do
  @moduledoc false
  alias Orbital.Ccsds.{Ndm, ParseError}
  alias Orbital.Ccsds.Ndm.Comprehensive.{Fields, Layout, Block, Collector}

  defstruct type: nil,
            spec: nil,
            parent: nil,
            sensors: [],
            position: -1,
            line_limit: 1_048_576,
            format: :kvn,
            kind: nil,
            fields: %{},
            comments: [],
            counts: %{},
            rank: -1,
            index: nil,
            metadata: nil,
            expected: nil,
            layout: nil,
            first: nil,
            last: nil,
            order: nil,
            count: 0,
            rows: [],
            batch_size: 1024,
            sink: nil,
            acc: nil,
            collect: true

  def new(spec), do: %__MODULE__{type: spec.type, spec: spec, acc: spec}

  def version(%{spec: %{version: v}} = b, v, _),
    do: %{b | kind: :header, sink: b.sink || (&Collector.event/2)}

  def version(b, _, n), do: ParseError.fail(:unsupported_version, n, b.spec.id)

  def open(%{kind: :determination} = b, :sensor, _) do
    %{b | kind: :sensor, parent: {b.fields, b.comments}, fields: %{}, comments: [], position: -1}
  end

  def open(%{kind: nil} = b, kind, n) do
    rank = b.spec.ranks[kind] || ParseError.fail(:unexpected_block, n, kind)
    key = b.spec.sections[kind]

    if rank < b.rank or (rank == b.rank and not Map.has_key?(b.spec.lists, kind)) or
         (rank > 0 and is_nil(b.metadata)),
       do: ParseError.fail(:unexpected_block, n, key)

    b.spec.fields.opening(kind, b.counts, n)

    expected =
      case b.expected do
        nil ->
          nil

        [head | tail] ->
          if head != if(kind == :trajectory, do: "ORB", else: String.upcase(key)),
            do: ParseError.fail(:invalid_value, n, b.spec.elements)

          tail

        [] ->
          ParseError.fail(:invalid_value, n, b.spec.elements)
      end

    i = Map.get(b.counts, kind, 0)

    %{
      b
      | kind: kind,
        rank: rank,
        counts: Map.put(b.counts, kind, i + 1),
        index: if(kind in b.spec.histories, do: i),
        expected: expected
    }
  end

  def open(b, kind, n), do: ParseError.fail(:unexpected_block, n, b.spec.sections[kind])

  def comment(%{fields: f, layout: nil, kind: k} = b, text, _)
      when map_size(f) == 0 and k not in [nil, :sensor] and b.sensors == [],
      do: %{b | comments: [:binary.copy(text) | b.comments]}

  def comment(_, _, n), do: ParseError.fail(:unexpected_comment, n, "COMMENT")

  def field(b, key, text, unit, n) do
    if b.layout || is_nil(b.kind), do: ParseError.fail(:unexpected_keyword, n, key)
    if Map.has_key?(b.fields, key), do: ParseError.fail(:duplicate_keyword, n, key)

    value =
      if b.kind == :user_defined do
        unless Regex.match?(~r/\AUSER_DEFINED_(?!COMPOSITION_)[A-Za-z0-9_]+\z/, key) and
                 text != "" and is_nil(unit), do: ParseError.fail(:unknown_keyword, n, key)

        :binary.copy(text)
      else
        Fields.parse(b.spec.fields, b.kind, key, text, unit, b.format, n)
      end

    pos =
      if b.spec.ordered and b.kind != :user_defined do
        i = Enum.find_index(b.spec.fields.table(b.kind), &(elem(&1, 0) == key))

        if i <= b.position or (b.kind == :determination and b.sensors != []),
          do: ParseError.fail(:unexpected_keyword, n, key)

        i
      else
        -1
      end

    %{b | position: pos, fields: Map.put(b.fields, :binary.copy(key), value)}
  end

  defp emit(b, event), do: %{b | acc: b.sink.(event, b.acc)}

  defp block(b, n) do
    f = b.spec.fields.defaults(b.kind, b.fields, n)
    scale = if b.metadata, do: b.metadata["TIME_SYSTEM"], else: f["TIME_SYSTEM"] || "UTC"
    Fields.epochs(b.spec.fields, b.kind, f, scale, n)
    b.spec.fields.validate(b.kind, f, n)

    %Block{
      sensors: Enum.reverse(b.sensors),
      kind: b.kind,
      fields: f,
      comments: Enum.reverse(b.comments)
    }
  end

  def prepare(%{layout: nil, kind: kind} = b, n) do
    unless kind in b.spec.histories, do: ParseError.fail(:unexpected_line, n, "data")
    block = block(b, n)
    layout = b.spec.layout.new(kind, block.fields, b.metadata, n)
    emit(%{b | layout: layout, fields: block.fields}, {:history_start, kind, b.index, block})
  end

  def prepare(b, _), do: b

  def line(b, text, n) do
    b = prepare(b, n)
    row = Layout.parse(b.layout, text, b.format, n)
    b = advance(b, row, n)

    row =
      if is_tuple(b.order) and b.sink == (&Collector.event/2) and elem(b.layout, 2) == nil,
        do: {row, b.order},
        else: row

    b = %{b | rows: [row | b.rows]}
    if rem(b.count, b.batch_size) == 0, do: flush(b), else: b
  end

  def advance(b, row, n) do
    order = Layout.check(b.layout, row, b.metadata["TIME_SYSTEM"], b.order, n)
    t = elem(row, 0)
    %{b | order: order, first: b.first || t, last: t, count: b.count + 1}
  end

  defp flush(%{rows: []} = b), do: b
  defp flush(b), do: emit(%{b | rows: []}, {:rows, b.kind, b.index, Enum.reverse(b.rows)})

  def close(%{kind: :sensor, parent: {fields, comments}} = b, :sensor, n) do
    f = b.spec.fields.defaults(:sensor, b.fields, n)
    b.spec.fields.validate(:sensor, f, n)

    if b.sensors != [] and hd(b.sensors)["SENSOR_NUMBER"] >= f["SENSOR_NUMBER"],
      do: ParseError.fail(:invalid_value, n, "SENSOR_NUMBER")

    %{
      b
      | kind: :determination,
        fields: fields,
        comments: comments,
        parent: nil,
        sensors: [f | b.sensors]
    }
  end

  def close(%{kind: k} = b, k, n) when k != nil do
    b = complete(b, n)

    %{
      b
      | kind: nil,
        position: -1,
        sensors: [],
        fields: %{},
        comments: [],
        layout: nil,
        count: 0,
        first: nil,
        last: nil,
        order: nil,
        index: nil
    }
  end

  def close(b, k, n), do: ParseError.fail(:unexpected_block, n, b.spec.sections[k] || "header")

  defp complete(%{kind: k, index: i} = b, n) when is_integer(i) do
    if b.count == 0, do: ParseError.fail(:missing_data, n, b.spec.sections[k])

    b.spec.layout.complete(b, n)
    emit(flush(b), {:history_end, k, b.index, b.count})
  end

  defp complete(%{kind: :header} = b, n),
    do:
      emit(b, {:header, Ndm.Fields.header(b.fields, b.spec.version, Enum.reverse(b.comments), n)})

  defp complete(b, n) do
    block = block(b, n)
    f = block.fields

    b =
      case b.kind do
        :metadata ->
          %{b | metadata: f, expected: if(f[b.spec.elements], do: Layout.csv(f[b.spec.elements]))}

        :user_defined when map_size(f) == 0 ->
          ParseError.fail(:missing_keyword, n, "USER_DEFINED")

        _ ->
          b
      end

    emit(b, {b.kind, block})
  end

  def finish(b, n) do
    if b.kind != nil, do: ParseError.fail(:unclosed_block, n, b.spec.sections[b.kind] || "header")
    unless b.metadata, do: ParseError.fail(:missing_keyword, n, "META_START")
    unless b.expected in [nil, []], do: ParseError.fail(:invalid_value, n, b.spec.elements)
    b.acc
  end
end
