defmodule Orbital.Ccsds.Oem.Builder do
  @moduledoc false
  alias Orbital.Ccsds.{Covariance, Ndm, Number, ParseError, Oem.Collector, Odm.Fields}
  import Orbital.Ccsds.Ndm.Fields, only: [check_epoch: 4, require_fields: 3]

  defstruct [
    :version,
    :line,
    :scale,
    :span,
    :previous_stop,
    :previous_cov,
    :acc,
    type: :oem,
    mode: :head,
    group: :header,
    values: %{},
    units: %{},
    pending: [],
    comments: [],
    row: 0,
    index: -1,
    sink: &Collector.event/2,
    collect: true,
    batch_size: 1024,
    rows: [],
    buffered: 0,
    width: nil,
    extras: %{},
    seen: false,
    line_limit: 1_048_576
  ]

  def new(:oem, version, line) do
    unless version in ["2.0", "3.0"], do: ParseError.fail(:unsupported_version, line, version)
    %__MODULE__{version: version, line: line}
  end

  defp emit(s, event), do: %{s | acc: s.sink.(event, s.acc)}
  def comment(s, text), do: %{s | pending: [:binary.copy(text) | s.pending]}
  defp attach(%{pending: []} = s), do: s
  defp attach(s), do: %{s | comments: s.pending ++ s.comments, pending: []}

  def start_meta(%{mode: mode} = s, line) when mode in [:head, :data, :after_cov] do
    s =
      if mode == :head do
        h = Ndm.Fields.header(s.values, s.version, Enum.reverse(s.comments), s.line)
        emit(s, {:header, h})
      else
        close_segment(s, line)
      end

    %{
      s
      | index: s.index + 1,
        group: :metadata,
        mode: :meta,
        values: %{},
        comments: [],
        line: line,
        previous_cov: nil,
        seen: false
    }
  end

  def start_meta(_, line), do: ParseError.fail(:unexpected_block, line, "META_START")

  def stop_meta(%{mode: :meta} = s, line) do
    s = metadata(s, s.values, s.line)
    s = emit(s, {:segment, s.index, s.values, Enum.reverse(s.comments)})
    %{s | group: :samples, mode: :data, values: %{}, comments: [], line: line}
  end

  def stop_meta(_, line), do: ParseError.fail(:unexpected_block, line, "META_STOP")

  def metadata(s, v, line) do
    epochs = Fields.metadata_epochs(:oem, v, line)
    start = epochs["START_TIME"]
    stop = epochs["STOP_TIME"]
    first = epochs["USEABLE_START_TIME"] || start
    last = epochs["USEABLE_STOP_TIME"] || stop

    unless start <= first and first <= last and last <= stop,
      do: ParseError.fail(:epoch_order, line, "USEABLE span")

    if s.scale && s.scale != v["TIME_SYSTEM"],
      do: ParseError.fail(:time_system_mismatch, line, "TIME_SYSTEM")

    %{s | scale: v["TIME_SYSTEM"], span: {start, stop, first, last}}
  rescue
    e in ParseError -> reraise ParseError.locate(e, s), __STACKTRACE__
  end

  def xml_cov(%{mode: :after_cov} = s, line),
    do: %{s | mode: :cov, group: :covariance, line: line, row: 0}

  def xml_cov(s, line), do: start_cov(s, line)

  def start_cov(%{mode: :data} = s, line) do
    s = flush(s, :states)
    %{s | mode: :cov, group: :covariance, line: line, row: 0}
  end

  def start_cov(_, line), do: ParseError.fail(:unexpected_block, line, "COVARIANCE_START")

  def stop_cov(%{mode: :cov} = s, line),
    do: %{save_cov(s) | mode: :after_cov, group: nil, line: line}

  def stop_cov(_, line), do: ParseError.fail(:unexpected_block, line, "COVARIANCE_STOP")

  def put(s, key, text, unit, line, context \\ nil) do
    group = if s.mode == :cov and key == "EPOCH", do: :covariance, else: Fields.group(:oem, key)
    unless group, do: ParseError.fail(:unknown_keyword, line, key)

    if (context && context != group) || group != s.group,
      do: ParseError.fail(:unexpected_block, line, key)

    s =
      if key == "EPOCH" and Map.has_key?(s.values, key), do: %{save_cov(s) | line: line}, else: s

    if Map.has_key?(s.values, key), do: ParseError.fail(:duplicate_keyword, line, key)
    value = Fields.value(key, text, unit, line, s.version, if(context, do: :xml, else: :strict))
    units = if unit, do: Map.put(s.units, :binary.copy(key), :binary.copy(unit)), else: s.units
    %{attach(s) | values: Map.put(s.values, :binary.copy(key), value), units: units}
  end

  def raw(%{mode: :data} = s, text, line) do
    delimiter = if :binary.match(text, "\t") == :nomatch, do: " ", else: [" ", "\t"]

    case :binary.split(text, delimiter, [:global, :trim_all]) do
      [epoch | numbers] when length(numbers) in [6, 9] ->
        sample(s, epoch, Enum.map(numbers, &Number.read(&1, line, "stateVector")), line)

      _ ->
        ParseError.fail(:invalid_row, line, "stateVector")
    end
  end

  def raw(%{mode: :cov, row: i} = s, text, line) when i < 6 do
    words = :binary.split(text, [" ", "\t"], [:global, :trim_all])

    unless length(words) == i + 1 and Map.has_key?(s.values, "EPOCH"),
      do: ParseError.fail(:invalid_row, line, "covarianceMatrix")

    keys = Enum.slice(Fields.covariance_keys(), div(i * (i + 1), 2), i + 1)

    values =
      Enum.zip_reduce(keys, words, s.values, fn key, word, acc ->
        Map.put(acc, key, Number.read(word, line, key))
      end)

    %{attach(s) | row: i + 1, values: values}
  end

  def raw(_, _, line), do: ParseError.fail(:unexpected_block, line, "data row")

  def sample(s, tag, values, line) do
    point = point(s, tag, line)

    s =
      if s.pending == [],
        do: s,
        else: emit(%{s | pending: []}, {:comments, s.index, Enum.reverse(s.pending)})

    append(s, :states, tag, point, values)
  end

  defp save_cov(s) do
    keys = Fields.covariance_keys()
    require_fields(s.values, keys, s.line)
    require_fields(s.values, ["EPOCH"], s.line)

    cov = %Covariance{
      epoch: s.values["EPOCH"],
      cov_ref_frame: s.values["COV_REF_FRAME"],
      units: s.units,
      comments: Enum.reverse(s.comments)
    }

    s = covariance(s, cov, Enum.map(keys, &Map.fetch!(s.values, &1)))
    %{s | values: %{}, row: 0, comments: [], units: %{}}
  end

  def covariance(s, cov, values) do
    point = point(s, cov.epoch, s.line)

    if s.previous_cov && point <= s.previous_cov,
      do: ParseError.fail(:epoch_order, s.line, "covarianceMatrix")

    extra = %{cov | epoch: nil, values: nil}
    extras = if extra == %Covariance{}, do: s.extras, else: Map.put(s.extras, s.buffered, extra)
    append(%{s | previous_cov: point, extras: extras}, :covariances, cov.epoch, point, values)
  end

  def point(%{span: {first, last, _, _}, scale: scale}, tag, line) do
    point = check_epoch(tag, scale, line, "EPOCH")

    unless first <= point and point <= last,
      do: ParseError.fail(:epoch_out_of_span, line, "EPOCH")

    point
  end

  defp append(s, kind, tag, point, values) do
    width = length(values)
    width = if is_nil(s.width) or s.width == width, do: width, else: :mixed
    s = %{s | rows: [{tag, point, values} | s.rows], buffered: s.buffered + 1, width: width}
    if s.buffered == s.batch_size, do: flush(s, kind), else: s
  end

  def flush(%{buffered: 0} = s, _), do: s

  def flush(s, kind) do
    mixed = s.width == :mixed

    batch =
      Ndm.Batch.pack(
        Enum.reverse(s.rows),
        s.buffered,
        if(mixed, do: 72, else: s.width * 8),
        mixed,
        s.extras
      )

    s = emit(s, {kind, s.index, batch})
    %{s | buffered: 0, rows: [], width: nil, extras: %{}, seen: s.seen or kind == :states}
  end

  defp close_segment(s, line) do
    s = flush(s, if(s.mode == :data, do: :states, else: :covariances))
    unless s.seen, do: ParseError.fail(:missing_keyword, line, "stateVector")
    s = check_segment(s, line)
    emit(s, {:segment_end, s.index})
  end

  def check_segment(%{span: {_, _, first, last}} = s, line) do
    if s.previous_stop && first < s.previous_stop,
      do: ParseError.fail(:epoch_order, line, "USEABLE_START_TIME")

    %{s | previous_stop: last}
  rescue
    e in ParseError -> reraise ParseError.locate(e, s), __STACKTRACE__
  end

  def validate_model(:oem, segments, header) do
    Orbital.Ccsds.Odm.Builder.validate_header(header)
    if segments == [], do: ParseError.fail(:invalid_combination, nil, "segment")

    Enum.reduce(segments, %__MODULE__{}, fn seg, b ->
      b = metadata(b, seg.metadata, nil)
      if seg.states.count == 0, do: ParseError.fail(:missing_keyword, nil, "stateVector")
      validate_history(seg.states, :states, b, seg.metadata)
      validate_history(seg.covariances, :covariances, b, seg.metadata)
      check_segment(b, nil)
    end)
  end

  # Segment.new! and the decoder validate each packed history. Recheck
  # labels when a caller changes the declared span or scale before writing.
  defp validate_history(%{kind: kind} = h, kind, b, meta) do
    if h.scale != b.scale or h.span != {meta["START_TIME"], meta["STOP_TIME"]} do
      Enum.reduce(Tuple.to_list(h.batches), nil, fn batch, prior ->
        Enum.reduce(0..(batch.count - 1), prior, fn i, prev ->
          point = point(b, Ndm.Batch.tag(batch, i), nil)

          if kind == :covariances and prev != nil and point <= prev,
            do: ParseError.fail(:epoch_order, nil, "covarianceMatrix")

          point
        end)
      end)
    end
  end

  defp validate_history(_, kind, _, _), do: ParseError.fail(:invalid_row, nil, kind)

  def finish(s, line) do
    if s.mode in [:cov, :meta] or s.pending != [],
      do: ParseError.fail(:unexpected_block, line, s.group)

    if s.mode == :head do
      Ndm.Fields.header(s.values, s.version, [], s.line)
      ParseError.fail(:missing_keyword, line, "OBJECT_NAME")
    end

    s = close_segment(s, line)
    if s.collect, do: Collector.finish(s.acc), else: s.acc
  end
end
