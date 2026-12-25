defmodule Orbital.Ccsds.Ocm.Builder do
  @moduledoc false
  alias Orbital.Ccsds.{Ndm, ParseError}
  alias Orbital.Ccsds.Ocm.{Fields, Layout, Block, Collector}

  @sections [
    metadata: "meta",
    trajectory: "traj",
    physical: "phys",
    covariance: "cov",
    maneuver: "man",
    perturbations: "pert",
    orbit_determination: "od",
    user_defined: "user"
  ]
  @history [:trajectory, :covariance, :maneuver]
  @rank @sections |> Keyword.keys() |> Enum.with_index() |> Map.new()
  defstruct type: :ocm,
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

  def sections, do: @sections
  def version(b, "3.0", _), do: %{b | kind: :header, sink: b.sink || (&Collector.event/2)}
  def version(_, _, n), do: ParseError.fail(:unsupported_version, n, "CCSDS_OCM_VERS")

  def open(%{kind: nil} = b, kind, n) do
    rank = @rank[kind]
    key = @sections[kind]

    if rank < b.rank or (rank == b.rank and kind not in @history) or
         (rank > 0 and is_nil(b.metadata)),
       do: ParseError.fail(:unexpected_block, n, key)

    if kind == :orbit_determination and not Map.has_key?(b.counts, :perturbations),
      do: ParseError.fail(:missing_keyword, n, "PERT")

    expected =
      case b.expected do
        nil ->
          nil

        [head | tail] ->
          if head != if(kind == :trajectory, do: "ORB", else: String.upcase(key)),
            do: ParseError.fail(:invalid_value, n, "OCM_DATA_ELEMENTS")

          tail

        [] ->
          ParseError.fail(:invalid_value, n, "OCM_DATA_ELEMENTS")
      end

    i = Map.get(b.counts, kind, 0)

    %{
      b
      | kind: kind,
        rank: rank,
        counts: Map.put(b.counts, kind, i + 1),
        index: if(kind in @history, do: i),
        expected: expected
    }
  end

  def open(_, kind, n), do: ParseError.fail(:unexpected_block, n, @sections[kind])

  def comment(%{fields: f, layout: nil, kind: k} = b, text, _) when map_size(f) == 0 and k != nil,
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
        Fields.parse(b.kind, key, text, unit, b.format, n)
      end

    %{b | fields: Map.put(b.fields, :binary.copy(key), value)}
  end

  defp emit(b, event), do: %{b | acc: b.sink.(event, b.acc)}

  defp block(b, n) do
    f = Fields.defaults(b.kind, b.fields, n)
    scale = if b.metadata, do: b.metadata["TIME_SYSTEM"], else: f["TIME_SYSTEM"] || "UTC"
    Fields.epochs(b.kind, f, scale, n)
    %Block{kind: b.kind, fields: f, comments: Enum.reverse(b.comments)}
  end

  def prepare(%{layout: nil, kind: kind} = b, n) when kind in @history do
    block = block(b, n)
    layout = Layout.new(kind, block.fields, b.metadata, n)
    emit(%{b | layout: layout, fields: block.fields}, {:history_start, kind, b.index, block})
  end

  def prepare(%{layout: nil}, n), do: ParseError.fail(:unexpected_line, n, "data")
  def prepare(b, _), do: b

  def line(b, text, n) do
    b = prepare(b, n)
    row = Layout.parse(b.layout, text, b.format, n)
    b = advance(b, row, n)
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

  def close(%{kind: k} = b, k, n) when k != nil do
    b = complete(b, n)

    %{
      b
      | kind: nil,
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

  def close(_, k, n), do: ParseError.fail(:unexpected_block, n, @sections[k] || "header")

  defp complete(%{kind: k} = b, n) when k in @history do
    if b.count == 0, do: ParseError.fail(:missing_data, n, @sections[k])

    if k == :trajectory do
      a = b.fields["USEABLE_START_TIME"]
      z = b.fields["USEABLE_STOP_TIME"]
      Layout.ordered(b.first, a || b.first, b.metadata, "USEABLE_START_TIME", n)
      Layout.ordered(a || b.first, z || b.last, b.metadata, "USEABLE_STOP_TIME", n)
      Layout.ordered(z || b.last, b.last, b.metadata, "USEABLE_STOP_TIME", n)
    end

    emit(flush(b), {:history_end, k, b.index, b.count})
  end

  defp complete(%{kind: :header} = b, n),
    do: emit(b, {:header, Ndm.Fields.header(b.fields, "3.0", Enum.reverse(b.comments), n)})

  defp complete(b, n) do
    block = block(b, n)
    f = block.fields

    b =
      case b.kind do
        :metadata ->
          if f["TIME_SYSTEM"] == "SCLK",
            do: Ndm.Fields.require_fields(f, ~w(SCLK_OFFSET_AT_EPOCH SCLK_SEC_PER_SI_SEC), n)

          %{
            b
            | metadata: f,
              expected: if(f["OCM_DATA_ELEMENTS"], do: Layout.csv(f["OCM_DATA_ELEMENTS"]))
          }

        :physical ->
          q = ~w(OEB_Q1 OEB_Q2 OEB_Q3 OEB_QC)
          if Enum.any?(q, &Map.has_key?(f, &1)), do: Ndm.Fields.require_fields(f, q, n)

          if is_number(f["OEB_QC"]) and f["OEB_QC"] < 0 and f["OEB_QC"] != -999,
            do: ParseError.fail(:invalid_value, n, "OEB_QC")

          b

        :user_defined when map_size(f) == 0 ->
          ParseError.fail(:missing_keyword, n, "USER_DEFINED")

        _ ->
          b
      end

    emit(b, {b.kind, block})
  end

  def finish(b, n) do
    if b.kind != nil, do: ParseError.fail(:unclosed_block, n, @sections[b.kind] || "header")
    unless b.metadata, do: ParseError.fail(:missing_keyword, n, "META_START")
    unless b.expected in [nil, []], do: ParseError.fail(:invalid_value, n, "OCM_DATA_ELEMENTS")
    b.acc
  end
end
