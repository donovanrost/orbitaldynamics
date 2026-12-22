defmodule Orbital.Ccsds.Cdm.Builder do
  @moduledoc false
  alias Orbital.Ccsds.{Cdm, ParseError}
  alias Orbital.Ccsds.Cdm.{Fields, Object, Covariance, Value}
  alias Orbital.Ccsds.Ndm.Fields, as: Common

  defstruct type: :cdm,
            version: nil,
            # nil selects the strict path. Producer evidence accumulates in reverse order.
            deviations: nil,
            rank: -1,
            block: nil,
            blocks: %{},
            comments: %{},
            pending: [],
            objects: [],
            header: nil,
            relative: nil,
            relative_comments: [],
            user: [],
            user_keys: MapSet.new()

  def new(:cdm, version, _) when version in ["1.0", "2.0"], do: %__MODULE__{version: version}
  def new(_, _, line), do: ParseError.fail(:unsupported_version, line, "CCSDS_CDM_VERS")
  def pending(s, text), do: %{s | pending: [text | s.pending]}

  def comment(s, block, text),
    do: %{s | comments: Map.update(s.comments, block, [text], &[text | &1])}

  def field(s, "USER_DEFINED_" <> name = key, text, nil, expected, line)
      when expected in [:kvn, :user] do
    if s.version != "2.0" or length(s.objects) != 1 or name == "" or
         not Regex.match?(~r/^[A-Z0-9_]+$/, name),
       do: ParseError.fail(:unknown_keyword, line, key)

    if s.pending != [] and s.block == :user,
      do: ParseError.fail(:unexpected_comment, line, "COMMENT")

    if MapSet.member?(s.user_keys, name), do: ParseError.fail(:duplicate_keyword, line, key)
    s = flush(s, :user)
    %{s | user: [{name, text} | s.user], user_keys: MapSet.put(s.user_keys, name), block: :user}
  end

  def field(s, key, text, unit, expected, line) do
    spec = Fields.lookup(s.version, key, if(expected == :xyz, do: :xyz, else: s.block))
    if is_nil(spec), do: ParseError.fail(:unknown_keyword, line, key)
    {block, rank, kind, required_unit} = spec
    if expected not in [:kvn, block], do: ParseError.fail(:unexpected_block, line, key)
    s = if key == "OBJECT" and expected == :kvn, do: next_object(s, line), else: s
    if s.block == :user, do: ParseError.fail(:unexpected_block, line, key)
    values = Map.get(s.blocks, block, %{})
    if Map.has_key?(values, key), do: ParseError.fail(:duplicate_keyword, line, key)

    if s.pending != [] and block == s.block,
      do: ParseError.fail(:unexpected_comment, line, "COMMENT")

    if rank <= s.rank, do: ParseError.fail(:unexpected_order, line, key)

    if s.header == nil and block not in [:header, :relative],
      do: ParseError.fail(:missing_keyword, line, "OBJECT")

    {text, unit} =
      if expected == :kvn and kind not in [:text, :epoch],
        do: Value.kvn_value(text, key, line),
        else: {text, unit}

    {s, value} =
      if is_nil(s.deviations) or block not in [:relative, :metadata, :od, :additional] do
        Value.unit!(key, unit, required_unit, s.version, expected, line)
        {s, Value.parse(kind, text, key, s.version, values, line)}
      else
        Cdm.Producer.parse(s, key, text, unit, spec, expected, values, line)
      end

    if key == "OBJECT" and value != "OBJECT#{length(s.objects) + 1}",
      do: ParseError.fail(:invalid_value, line, key)

    s = flush(s, block)
    %{s | rank: rank, block: block, blocks: Map.put(s.blocks, block, Map.put(values, key, value))}
  end

  defp flush(%{pending: []} = s, _), do: s

  defp flush(s, block),
    do: %{s | pending: [], comments: Map.update(s.comments, block, s.pending, &(s.pending ++ &1))}

  defp comments(s, block), do: s.comments |> Map.get(block, []) |> Enum.reverse()
  def metadata(s, line), do: next_object(s, line)

  defp next_object(%{header: nil} = s, line) do
    h = required(s, :header, line)
    r = required(s, :relative, line)
    relative!(r, s.version, line)

    header = %{
      Common.header(h, s.version, comments(s, :header), line)
      | message_for: h["MESSAGE_FOR"]
    }

    %{
      s
      | blocks: %{},
        rank: -1,
        header: header,
        relative: r,
        relative_comments: comments(s, :relative),
        comments: Map.drop(s.comments, [:header, :relative])
    }
  end

  defp next_object(s, line) do
    if s.objects != [], do: ParseError.fail(:unexpected_block, line, "OBJECT")
    obj = object(s, line)
    %{s | objects: [obj], blocks: %{}, comments: %{}, rank: -1}
  end

  def finish(s, line) do
    unless length(s.objects) == 1, do: ParseError.fail(:missing_keyword, line, "OBJECT2")
    if s.pending != [], do: ParseError.fail(:unexpected_comment, line, "COMMENT")
    [first] = s.objects
    second = object(s, line)

    for key <- ~w(REF_FRAME ALT_COV_REF_FRAME),
        a = first.metadata[key],
        b = second.metadata[key],
        a != b,
        do: ParseError.fail(:frame_mismatch, line, key)

    %Cdm{
      header: s.header,
      deviations: Enum.reverse(s.deviations || []),
      relative: s.relative,
      relative_comments: s.relative_comments,
      objects: {first, second},
      user_defined: Enum.reverse(s.user),
      user_comments: comments(s, :user)
    }
  end

  defp required(s, block, line) do
    data = Map.get(s.blocks, block, %{})
    Common.require_fields(data, Fields.required(s.version, block), line)
    data
  end

  defp object(s, line) do
    m = required(s, :metadata, line)
    state = required(s, :state, line)
    rtn = matrix(s, :rtn, "RTN", line)
    extra = Map.get(s.blocks, :additional, %{})

    if s.version == "2.0" do
      if m["EPHEMERIS_NAME"] == "ODM", do: Common.require_fields(m, ["ODM_MSG_LINK"], line)

      if m["ODM_MSG_LINK"] && m["EPHEMERIS_NAME"] != "ODM",
        do: ParseError.fail(:invalid_value, line, "EPHEMERIS_NAME")

      if extra["OEB_PARENT_FRAME"] == "UNKNOWN" && extra["OEB_Q1"],
        do: ParseError.fail(:invalid_value, line, "OEB_Q1")

      complete!(extra, ~w(OEB_Q1 OEB_Q2 OEB_Q3 OEB_QC), line)
      if extra["OEB_Q1"], do: Common.require_fields(extra, ["OEB_PARENT_FRAME"], line)

      if extra["COV_CONFIDENCE"],
        do: Common.require_fields(extra, ["COV_CONFIDENCE_METHOD"], line)
    end

    alt = alternate(s, m, line)

    %Object{
      metadata: m,
      state: tuple(state, Fields.state_keys()),
      covariance: rtn,
      alt_covariance: alt,
      od: present(s, Map.get(s.blocks, :od, %{})),
      additional: present(s, extra),
      covariance_metadata: Map.get(s.blocks, :covariance_metadata, %{}),
      comments:
        for(
          {block, list} <- s.comments,
          block != :user,
          into: %{},
          do: {block, Enum.reverse(list)}
        )
    }
  end

  # Keep placeholders until the object closes so duplicates and misplaced comments still fail.
  defp present(%{deviations: nil}, fields), do: fields
  defp present(_, fields), do: Map.reject(fields, fn {_, value} -> is_nil(value) end)

  defp alternate(s, m, line) do
    type = m["ALT_COV_TYPE"]
    if type, do: Common.require_fields(m, ["ALT_COV_REF_FRAME"], line)

    if (m["ALT_COV_REF_FRAME"] && is_nil(type)) || (s.blocks[:xyz] && type != "XYZ") ||
         (s.blocks[:sigma] && type != "CSIG3EIGVEC3"),
       do: ParseError.fail(:unexpected_block, line, "ALT_COV_TYPE")

    case type do
      nil ->
        nil

      "XYZ" ->
        matrix(s, :xyz, m["ALT_COV_REF_FRAME"], line)

      "CSIG3EIGVEC3" ->
        %Covariance{
          frame: m["ALT_COV_REF_FRAME"],
          kind: :sigma_eigenvectors,
          values: required(s, :sigma, line)["CSIG3EIGVEC3"]
        }
    end
  end

  defp matrix(s, block, frame, line) do
    data = required(s, block, line)
    keys = Fields.keys(block)
    count = map_size(data)
    selected = Enum.take(keys, count)

    unless count in [21, 28, 36, 45] and Enum.all?(selected, &Map.has_key?(data, &1)),
      do:
        ParseError.fail(:incomplete_covariance, line, Enum.find(keys, &(!Map.has_key?(data, &1))))

    %Covariance{frame: frame, kind: :lower_triangular, values: tuple(data, selected)}
  end

  defp tuple(values, keys), do: keys |> Enum.map(&Map.fetch!(values, &1)) |> List.to_tuple()

  defp complete!(values, keys, line) do
    if Enum.any?(keys, &Map.has_key?(values, &1)), do: Common.require_fields(values, keys, line)
  end

  defp relative!(_, "1.0", _), do: :ok

  defp relative!(r, "2.0", line) do
    complete!(r, ~w(RELATIVE_POSITION_R RELATIVE_POSITION_T RELATIVE_POSITION_N), line)
    complete!(r, ~w(RELATIVE_VELOCITY_R RELATIVE_VELOCITY_T RELATIVE_VELOCITY_N), line)
    types = String.split(r["SCREEN_TYPE"] || "", ",", trim: true) |> Enum.map(&String.trim/1)
    if "SHAPE" in types, do: Common.require_fields(r, ["SCREEN_VOLUME_SHAPE"], line)

    if Enum.any?(types, &(&1 in ~w(PC PC_MAX))),
      do: Common.require_fields(r, ["SCREEN_PC_THRESHOLD"], line)

    if r["SCREEN_VOLUME_SHAPE"],
      do: Common.require_fields(r, ~w(SCREEN_ENTRY_TIME SCREEN_EXIT_TIME), line)

    case r["SCREEN_VOLUME_SHAPE"] do
      "SPHERE" ->
        Common.require_fields(r, ["SCREEN_VOLUME_RADIUS"], line)

      v when v in ["BOX", "ELLIPSOID"] ->
        Common.require_fields(
          r,
          ~w(SCREEN_VOLUME_FRAME SCREEN_VOLUME_X SCREEN_VOLUME_Y SCREEN_VOLUME_Z),
          line
        )

      _ ->
        :ok
    end
  end
end
