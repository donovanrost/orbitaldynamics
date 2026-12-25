defmodule Orbital.Ccsds.Tdm.Builder do
  @moduledoc false
  alias Orbital.Ccsds.Ndm.Fields, as: Common
  alias Orbital.Ccsds.{ParseError, Tdm.Fields, Tdm.Segment}

  defstruct [
    :version,
    :config,
    :index,
    :sink,
    :acc,
    batch_size: 1024,
    collect: true,
    rows: [],
    count: 0,
    comment_bytes: 0,
    comment_count: 0,
    type: :tdm,
    mode: :header,
    values: %{},
    comments: [],
    last: %{}
  ]

  def new(:tdm, version, line) do
    unless version in ["1.0", "2.0"], do: ParseError.fail(:unsupported_version, line, version)
    %__MODULE__{version: version}
  end

  def comment(%{mode: mode, values: value, count: count} = builder, text, line) do
    unless (mode in [:header, :metadata] and value == %{}) or
             (mode == :data and count == 0),
           do: ParseError.fail(:unexpected_comment, line, "COMMENT")

    bytes = builder.comment_bytes + byte_size(text)

    if bytes > 1_048_576 or builder.comment_count >= 16_384,
      do: ParseError.fail(:comment_limit, line, "COMMENT")

    %{
      builder
      | comments: [detach(text) | builder.comments],
        comment_bytes: bytes,
        comment_count: builder.comment_count + 1
    }
  end

  def field(%{mode: mode} = builder, key, value, line) when mode in [:header, :metadata] do
    keys = if mode == :header, do: Fields.header(), else: Fields.metadata()
    unless key in keys, do: ParseError.fail(:unknown_keyword, line, key)
    if Map.has_key?(builder.values, key), do: ParseError.fail(:duplicate_keyword, line, key)
    Fields.version!(key, builder.version, line)
    %{builder | values: Map.put(builder.values, key, detach(Fields.read(key, value, line, :kvn)))}
  end

  def field(_, key, _, line), do: ParseError.fail(:unexpected_block, line, key)

  def close_header(builder, line) do
    header = Common.header(builder.values, builder.version, Enum.reverse(builder.comments), line)
    emit(%{builder | mode: :done}, {:header, header})
  end

  def metadata(%{mode: :header} = builder, line), do: metadata(close_header(builder, line), line)

  def metadata(%{mode: :done} = builder, _),
    do: %{
      builder
      | mode: :metadata,
        values: %{},
        comments: [],
        comment_count: 0,
        comment_bytes: 0,
        count: 0,
        index: (builder.index || -1) + 1,
        last: %{}
    }

  def metadata(_, line), do: ParseError.fail(:unexpected_block, line, "META_START")

  def close_meta(%{mode: :metadata} = builder, line) do
    config = configuration(builder.values, builder.version, line)

    segment = %Segment{
      metadata: builder.values,
      comments: comments(%{}, :metadata, builder.comments)
    }

    emit(
      %{
        builder
        | config: config,
          mode: :after_meta,
          values: %{},
          comments: [],
          comment_count: 0,
          comment_bytes: 0
      },
      {:segment, builder.index, segment}
    )
  end

  def close_meta(_, line), do: ParseError.fail(:unexpected_block, line, "META_STOP")
  def data(%{mode: :after_meta} = builder, _), do: %{builder | mode: :data}
  def data(_, line), do: ParseError.fail(:unexpected_block, line, "DATA_START")

  def close_data(%{mode: :data, count: 0}, line),
    do: ParseError.fail(:missing_observation, line, "data")

  def close_data(%{mode: :data} = builder, _) do
    builder = flush(builder)

    emit(
      %{builder | mode: :done, comments: [], last: %{}, config: nil},
      {:segment_end, builder.index, Enum.reverse(builder.comments)}
    )
  end

  def close_data(_, line), do: ParseError.fail(:unexpected_block, line, "DATA_STOP")

  defp flush(%{rows: []} = b), do: b
  defp flush(b), do: emit(%{b | rows: []}, {:observations, b.index, Enum.reverse(b.rows)})
  defp emit(b, event), do: %{b | acc: b.sink.(event, b.acc)}

  defp detach(text) when is_binary(text) and byte_size(text) > 64 do
    if :binary.referenced_byte_size(text) > byte_size(text), do: :binary.copy(text), else: text
  end

  defp detach(value), do: value

  defp comments(metadata, _, []), do: metadata
  defp comments(metadata, key, values), do: Map.put(metadata, key, Enum.reverse(values))

  def finish(%{mode: :done} = builder, _),
    do: builder.acc

  def finish(_, line), do: ParseError.fail(:missing_keyword, line, "DATA_STOP")

  def configuration(metadata, version, line) do
    Common.require_fields(metadata, ~w(TIME_SYSTEM PARTICIPANT_1), line)
    mode = String.upcase(metadata["MODE"] || "")
    paths = Map.take(metadata, ~w(PATH PATH_1 PATH_2))

    allowed_paths =
      case mode do
        "SEQUENTIAL" -> [["PATH"]]
        "SINGLE_DIFF" -> [["PATH_1", "PATH_2"]]
        _ -> [[], ["PATH"], ["PATH_1", "PATH_2"]]
      end

    unless Enum.sort(Map.keys(paths)) in allowed_paths,
      do: ParseError.fail(:invalid_path, line, "PATH")

    Enum.each(paths, fn {key, path} ->
      unless Regex.match?(~r/\A[1-5](?:,[1-5])+\z/, path),
        do: ParseError.fail(:invalid_path, line, key)

      Enum.each(String.split(path, ","), &participant!(metadata, &1, line, key))
    end)

    for {key, _} <- metadata,
        index = Fields.index(key),
        do: participant!(metadata, index, line, key)

    if metadata["INTERPOLATION"],
      do: Common.require_fields(metadata, ["INTERPOLATION_DEGREE"], line)

    if Enum.any?(Map.keys(metadata), &String.starts_with?(&1, "CORRECTION_")),
      do: Common.require_fields(metadata, ["CORRECTIONS_APPLIED"], line)

    inventory =
      if types = metadata["DATA_TYPES"] do
        for key <- String.split(types, ","), into: MapSet.new() do
          key = String.trim(key)
          unless Fields.canonical(key), do: ParseError.fail(:invalid_data_types, line, key)
          Fields.version!(key, version, line)
          key
        end
      end

    first =
      metadata["START_TIME"] &&
        Common.check_epoch(metadata["START_TIME"], "UTC", line, "START_TIME")

    last =
      metadata["STOP_TIME"] && Common.check_epoch(metadata["STOP_TIME"], "UTC", line, "STOP_TIME")

    if first && last && first > last, do: ParseError.fail(:invalid_span, line, "STOP_TIME")
    scale = String.upcase(metadata["TIME_SYSTEM"])

    allowed =
      for key <- Fields.observations(),
          index = Fields.index(key) || 0,
          index == 0 or Map.has_key?(metadata, "PARTICIPANT_#{index}"),
          into: MapSet.new(),
          do: key

    %{
      scale: scale,
      first: scale == "UTC" && first,
      last: scale == "UTC" && last,
      allowed: allowed,
      inventory: inventory,
      missing_band: mode == "SINGLE_DIFF" and is_nil(metadata["RECEIVE_BAND"])
    }
  end

  defp participant!(metadata, index, line, key) do
    unless Map.has_key?(metadata, "PARTICIPANT_#{index}"),
      do: ParseError.fail(:unknown_participant, line, key)
  end

  def record(builder, key, epoch, text, format, line) do
    key = Fields.canonical(key) || ParseError.fail(:unknown_keyword, line, key)
    epoch = detach(epoch)
    last = validate_epoch(builder.config, builder.last, builder.version, key, epoch, line)
    {shared, _} = last.current_epoch
    row = {key, shared, detach(Fields.read(key, text, line, format))}
    count = builder.count + 1
    builder = %{builder | last: last, rows: [row | builder.rows], count: count}
    if rem(count, builder.batch_size) == 0, do: flush(builder), else: builder
  end

  def validate_epoch(config, last, version, key, epoch, line) do
    Fields.version!(key, version, line)

    unless MapSet.member?(config.allowed, key),
      do: ParseError.fail(:unknown_participant, line, key)

    if config.inventory && not MapSet.member?(config.inventory, key),
      do: ParseError.fail(:undeclared_data_type, line, key)

    if config.missing_band and key in ["RANGE", "RECEIVE_FREQ"],
      do: ParseError.fail(:missing_keyword, line, "RECEIVE_BAND")

    # Interleaved channels often share the exact time tag.
    {point, last} =
      case last[:current_epoch] do
        {^epoch, point} ->
          {point, last}

        _ ->
          point = Common.check_epoch(epoch, config.scale, line, key)
          {point, Map.put(last, :current_epoch, {epoch, point})}
      end

    # Transmit epochs may precede the reception span by the one-way light time
    # (Tracking Data Message §3.4.9 and Annex E-10/E-11).
    outside_span = (config.first && point < config.first) || (config.last && point > config.last)

    if outside_span && not String.starts_with?(key, "TRANSMIT_"),
      do: ParseError.fail(:epoch_out_of_span, line, key)

    case last[key] do
      ^point ->
        ParseError.fail(:duplicate_epoch, line, key)

      previous when is_tuple(previous) and previous > point ->
        ParseError.fail(:unordered_epoch, line, key)

      _ ->
        Map.put(last, key, point)
    end
  end
end
