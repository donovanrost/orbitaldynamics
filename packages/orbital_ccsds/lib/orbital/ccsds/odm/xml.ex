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

  def groups, do: @groups

  def families,
    do: %{
      "opm" => {:opm, __MODULE__},
      "omm" => {:omm, __MODULE__},
      "oem" => {:oem, Orbital.Ccsds.Oem.Xml}
    }

  defdelegate new(type, version, line), to: Builder
  defdelegate finish(builder, line), to: Builder
  def metadata(b, _), do: b
  def attribute?("USER_DEFINED", key, _), do: key == "parameter"
  def attribute?(_, key, parent), do: key == "units" and is_map_key(@groups, parent)
  def container?(tag), do: is_map_key(@groups, tag)
  def start(s, "data", "COMMENT", _, _), do: s

  def start(s, "data", tag, _, line) when is_map_key(@groups, tag) do
    group = @groups[tag]

    unless group in Fields.blocks(s.builder.type) and group not in [:header, :metadata],
      do: ParseError.fail(:unexpected_block, line, tag)

    if group in s.wrappers and group != :maneuver,
      do: ParseError.fail(:unexpected_block, line, tag)

    %{s | wrappers: MapSet.put(s.wrappers, group)}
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

  def stop(s, _, tag, _, _)
      when tag in ["body", "segment", "data", "ndm"] or is_map_key(@groups, tag), do: s

  def stop(s, parent, tag, val, line) do
    key = if tag == "USER_DEFINED", do: "USER_DEFINED_" <> (s.attr["parameter"] || ""), else: tag
    %{s | builder: Builder.put(s.builder, key, val, s.attr["units"], line, @groups[parent])}
  end
end
