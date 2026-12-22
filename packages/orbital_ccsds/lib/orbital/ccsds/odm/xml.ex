defmodule Orbital.Ccsds.Odm.Xml do
  @moduledoc false
  alias Orbital.Ccsds.ParseError
  alias Orbital.Ccsds.Odm.{Builder, Fields}

  @groups %{
    "header" => :header,
    "metadata" => :metadata,
    "stateVector" => :state,
    "meanElements" => :mean,
    "keplerianElements" => :keplerian,
    "spacecraftParameters" => :spacecraft,
    "tleParameters" => :tle,
    "covarianceMatrix" => :covariance,
    "maneuverParameters" => :maneuver,
    "userDefinedParameters" => :user
  }

  def families,
    do: %{"opm" => {:opm, __MODULE__}, "omm" => {:omm, __MODULE__}, "oem" => {:oem, __MODULE__}}

  defdelegate new(type, version, line), to: Builder
  defdelegate finish(builder, line), to: Builder
  def metadata(%{type: :oem} = b, line), do: Builder.start_meta(b, line)
  def metadata(b, _), do: b
  def attribute?("USER_DEFINED", key, _), do: key == "parameter"
  def attribute?(_, key, parent), do: key == "units" and is_map_key(@groups, parent)
  def container?(tag), do: is_map_key(@groups, tag)
  def start(s, "data", "COMMENT", _, _), do: s

  def start(s, "data", tag, _, line) when is_map_key(@groups, tag) do
    group = @groups[tag]

    unless group in Fields.blocks(s.builder.type) and group not in [:header, :metadata],
      do: ParseError.fail(:unexpected_block, line, tag)

    repeated = group == :maneuver or (s.builder.type == :oem and group in [:state, :covariance])
    if group in s.wrappers and not repeated, do: ParseError.fail(:unexpected_block, line, tag)

    if group == :state and :covariance in s.wrappers,
      do: ParseError.fail(:unexpected_block, line, tag)

    b =
      if s.builder.type == :oem and group == :covariance do
        Builder.start_cov(
          %{s.builder | mode: if(s.builder.mode == :after_cov, do: :data, else: s.builder.mode)},
          line
        )
      else
        s.builder
      end

    %{s | builder: b, row: %{}, wrappers: MapSet.put(s.wrappers, group)}
  end

  def start(s, parent, tag, _, line) when is_map_key(@groups, parent) do
    group = @groups[parent]

    unless tag == "COMMENT" or tag in Fields.keys(s.builder.type, group) or
             {group, tag} == {:user, "USER_DEFINED"},
           do: ParseError.fail(:unknown_keyword, line, tag)

    s
  end

  def start(_, _, tag, _, line), do: ParseError.fail(:unexpected_block, line, tag)

  def stop(s, _, "COMMENT", value, _), do: %{s | builder: Builder.comment(s.builder, value)}

  def stop(%{builder: %{type: :oem}} = s, "segment", "metadata", _, line),
    do: %{s | builder: Builder.stop_meta(s.builder, line)}

  def stop(%{builder: %{type: :oem}} = s, "data", "covarianceMatrix", _, line),
    do: %{s | builder: Builder.stop_cov(s.builder, line)}

  def stop(%{builder: %{type: :oem}} = s, "data", "stateVector", _, line) do
    keys = Fields.keys(:opm, :state)
    acc = ~w(X_DDOT Y_DDOT Z_DDOT)
    keys = if Enum.any?(acc, &Map.has_key?(s.row, &1)), do: keys ++ acc, else: keys
    Builder.require_fields(s.row, keys, line)

    %{
      s
      | builder:
          Builder.sample(
            s.builder,
            s.row["EPOCH"],
            Enum.map(tl(keys), &Map.fetch!(s.row, &1)),
            line
          )
    }
  end

  def stop(s, _, tag, _, _)
      when tag in ["body", "segment", "data", "ndm"] or is_map_key(@groups, tag), do: s

  def stop(%{builder: %{type: :oem}} = s, "stateVector", key, val, line) do
    state_field(s, key, val, s.attr["units"], line)
  end

  def stop(s, parent, tag, val, line) do
    key = if tag == "USER_DEFINED", do: "USER_DEFINED_" <> (s.attr["parameter"] || ""), else: tag
    %{s | builder: Builder.put(s.builder, key, val, s.attr["units"], line, @groups[parent])}
  end

  @state_keys Fields.keys(:oem, :state)
  def state_field(s, key, val, unit, line) when key in @state_keys do
    if Map.has_key?(s.row, key), do: ParseError.fail(:duplicate_keyword, line, key)
    n = Fields.value(key, val, unit, line, s.builder.version, :xml)
    %{s | row: Map.put(s.row, key, n)}
  end

  def state_field(_, key, _, _, line), do: ParseError.fail(:unknown_keyword, line, key)
end
