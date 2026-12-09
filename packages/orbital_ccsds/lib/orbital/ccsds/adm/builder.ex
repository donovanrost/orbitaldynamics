defmodule Orbital.Ccsds.Adm.Segment do
  @moduledoc "Attitude segment with ordered AEM samples or epoch and ordered APM blocks."
  defstruct metadata: %{},
            metadata_comments: [],
            data_comments: [],
            samples: [],
            epoch: nil,
            blocks: []
end

defmodule Orbital.Ccsds.Adm.Builder do
  @moduledoc false
  alias Orbital.Ccsds.{Adm.Block, Adm.Fields, Adm.Segment, Ndm, ParseError}

  defstruct [
    :type,
    :version,
    :header,
    :block,
    :span,
    :previous_span,
    :last_epoch,
    :columns,
    section: :header,
    header_fields: %{},
    header_comments: [],
    index: -1,
    segment: %Segment{},
    segments: []
  ]

  def new(type, v, line) do
    unless v in ["1.0", "2.0"],
      do:
        ParseError.fail(
          :unsupported_version,
          line,
          "CCSDS_#{String.upcase(to_string(type))}_VERS"
        )

    %__MODULE__{type: type, version: v}
  end

  def metadata(%{section: section} = b, line) when section in [:header, :closed] do
    h =
      b.header ||
        Ndm.Fields.header(b.header_fields, b.version, Enum.reverse(b.header_comments), line)

    %{b | header: h, section: :metadata, index: -1, segment: %Segment{}, last_epoch: nil}
  end

  def metadata(_, line), do: ParseError.fail(:unexpected_block, line, "metadata")

  def field(%{section: section} = b, k, v, line) when section in [:header, :metadata] do
    if v == "", do: ParseError.fail(:invalid_value, line, k)

    if section == :header do
      i = Fields.ordered!(Fields.header(b.version), b.index, k, line)
      %{b | header_fields: Map.put(b.header_fields, k, v), index: i}
    else
      i = Fields.ordered!(Fields.metadata(b.type, b.version), b.index, k, line)
      %{b | segment: %{b.segment | metadata: Map.put(b.segment.metadata, k, v)}, index: i}
    end
  end

  def comment(%{section: :header, index: -1} = b, v, _),
    do: %{b | header_comments: [v | b.header_comments]}

  def comment(%{section: :metadata, index: -1} = b, v, _),
    do: %{b | segment: %{b.segment | metadata_comments: [v | b.segment.metadata_comments]}}

  def comment(%{section: :data, block: %Block{fields: []} = block} = b, v, _),
    do: %{b | block: %{block | comments: [v | block.comments]}}

  def comment(%{section: :data, block: nil, segment: %{epoch: nil, samples: []}} = b, v, _),
    do: %{b | segment: %{b.segment | data_comments: [v | b.segment.data_comments]}}

  def comment(_, _, line), do: ParseError.fail(:unexpected_comment, line, "COMMENT")

  def close_meta(%{section: :metadata} = b, line) do
    m = b.segment.metadata
    Fields.check_meta(b.type, b.version, m, line)
    b = %{b | section: :ready}

    if b.type == :aem do
      scale = m["TIME_SYSTEM"]
      start = Fields.epoch(m["START_TIME"], scale, line, "START_TIME")
      stop = Fields.epoch(m["STOP_TIME"], scale, line, "STOP_TIME")

      first =
        if m["USEABLE_START_TIME"],
          do: Fields.epoch(m["USEABLE_START_TIME"], scale, line, "USEABLE_START_TIME"),
          else: start

      last =
        if m["USEABLE_STOP_TIME"],
          do: Fields.epoch(m["USEABLE_STOP_TIME"], scale, line, "USEABLE_STOP_TIME"),
          else: stop

      unless start <= first and first <= last and last <= stop,
        do: ParseError.fail(:invalid_span, line, "START_TIME")

      {left, right} = if b.version == "1.0", do: {start, stop}, else: {first, last}

      case b.previous_span do
        {^scale, prior} when prior > left ->
          ParseError.fail(:invalid_span, line, "START_TIME")

        {other, _} when other != scale and b.version == "1.0" ->
          ParseError.fail(:inconsistent_time_system, line, "TIME_SYSTEM")

        {other, prior} when other != scale ->
          previous_key = Fields.tai_key(other, prior)
          current_key = Fields.tai_key(scale, left)

          if previous_key && current_key && previous_key > current_key,
            do: ParseError.fail(:invalid_span, line, "START_TIME")

        _ ->
          :ok
      end

      %{b | columns: Fields.columns(m), span: {start, stop}, previous_span: {scale, right}}
    else
      b
    end
  end

  def close_meta(_, line), do: ParseError.fail(:unexpected_block, line, "metadata")
  def data(%{section: :ready} = b, _), do: %{b | section: :data}
  def data(_, line), do: ParseError.fail(:unexpected_block, line, "data")

  def row(%{type: :aem, section: :data} = b, epoch, values, line) do
    time = Fields.epoch(epoch, b.segment.metadata["TIME_SYSTEM"], line, "EPOCH")
    {left, right} = b.span

    if time < left or time > right or (b.last_epoch && time <= b.last_epoch),
      do: ParseError.fail(:invalid_epoch_order, line, "EPOCH")

    tuple = List.to_tuple([epoch | numbers(b.columns, values, line)])
    %{b | last_epoch: time, segment: %{b.segment | samples: [tuple | b.segment.samples]}}
  end

  defp numbers([k | ks], [v | vs], line), do: [Fields.number(v, k, line) | numbers(ks, vs, line)]
  defp numbers([], [], _), do: []
  defp numbers(_, _, line), do: ParseError.fail(:invalid_row, line, "attitudeState")

  def epoch(%{type: :apm, section: :data, segment: %{epoch: nil}} = b, value, line) do
    Fields.epoch(value, b.segment.metadata["TIME_SYSTEM"], line, "EPOCH")
    %{b | segment: %{b.segment | epoch: value}}
  end

  def epoch(_, _, line), do: ParseError.fail(:unexpected_keyword, line, "EPOCH")

  def open(%{type: :apm, section: :data, block: nil} = b, type, line) do
    unless type in Block.names(), do: ParseError.fail(:unexpected_block, line, type)
    %{b | block: %Block{type: type}}
  end

  def open(_, type, line), do: ParseError.fail(:unexpected_block, line, type)

  def member(%{block: %Block{} = block} = b, key, text, unit, line) do
    value = Block.value(key, text, unit, b.segment.metadata["TIME_SYSTEM"], line)
    %{b | block: %{block | fields: [{key, value} | block.fields]}}
  end

  def member(_, key, _, _, line), do: ParseError.fail(:unexpected_keyword, line, key)

  def close_block(%{block: %Block{type: type} = block} = b, type, line) do
    block =
      Block.validate!(
        %{block | fields: Enum.reverse(block.fields), comments: Enum.reverse(block.comments)},
        b.version,
        line
      )

    %{b | block: nil, segment: %{b.segment | blocks: [block | b.segment.blocks]}}
  end

  def close_block(_, type, line), do: ParseError.fail(:unexpected_block, line, type)

  def close_data(%{section: :data, block: nil} = b, line) do
    s = b.segment

    if (b.type == :aem and s.samples == []) or
         (b.type == :apm and (s.epoch == nil or s.blocks == [])),
       do: ParseError.fail(:missing_data, line, "data")

    s = %{
      s
      | samples: Enum.reverse(s.samples),
        blocks: Enum.reverse(s.blocks),
        metadata_comments: Enum.reverse(s.metadata_comments),
        data_comments: Enum.reverse(s.data_comments)
    }

    if b.type == :apm, do: Block.validate_order!(s.blocks, b.version, line)

    %{b | section: :closed, segments: [s | b.segments]}
  end

  def close_data(_, line), do: ParseError.fail(:unexpected_block, line, "data")
  def finish(%{section: :closed} = b, _), do: {b.type, b.header, Enum.reverse(b.segments)}
  def finish(_, line), do: ParseError.fail(:missing_data, line, "data")
end
