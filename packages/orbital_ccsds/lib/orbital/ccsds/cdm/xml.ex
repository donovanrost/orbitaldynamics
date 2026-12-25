defmodule Orbital.Ccsds.Cdm.Xml do
  @moduledoc false
  alias Orbital.Ccsds.{Cdm.Builder, Cdm.Fields, ParseError}
  defdelegate new(type, v, line), to: Builder
  defdelegate metadata(s, line), to: Builder
  defdelegate finish(s, line), to: Builder

  @blocks %{
    "header" => :header,
    "relativeMetadataData" => :relative,
    "relativeStateVector" => :relative,
    "metadata" => :metadata,
    "data" => :data,
    "odParameters" => :od,
    "additionalParameters" => :additional,
    "physicalParameters" => :additional,
    "stateVector" => :state,
    "covarianceMatrix" => :rtn,
    "covarianceMatrixRTN" => :rtn,
    "covarianceMatrixXYZ" => :xyz,
    "covarianceMatrixSig3Eigvec3" => :sigma,
    "additionalCovariance" => :covariance_metadata,
    "userDefinedParameters" => :user
  }
  @wrappers1 ~w(odParameters additionalParameters stateVector covarianceMatrix)
  @wrappers2 ~w(odParameters physicalParameters stateVector covarianceMatrixRTN covarianceMatrixXYZ covarianceMatrixSig3Eigvec3 additionalCovariance)
  @relative_vector ~w(RELATIVE_POSITION_R RELATIVE_POSITION_T RELATIVE_POSITION_N RELATIVE_VELOCITY_R RELATIVE_VELOCITY_T RELATIVE_VELOCITY_N)
  def relative_vector, do: @relative_vector

  for {v, tags} <- [{"1.0", @wrappers1}, {"2.0", @wrappers2}] do
    wrappers = for tag <- tags, do: {Map.fetch!(@blocks, tag), tag}
    def wrappers(unquote(v)), do: unquote(Macro.escape(wrappers))
  end

  def container?(tag), do: is_map_key(@blocks, tag)
  def attribute?("USER_DEFINED", "parameter", "userDefinedParameters"), do: true

  def attribute?(tag, "units", parent),
    do: is_map_key(@blocks, parent) and not container?(tag) and tag != "COMMENT"

  def attribute?(_, _, _), do: false

  def start(s, "body", "relativeMetadataData", _, line) do
    if "segment" in s.seen or "relativeMetadataData" in s.seen,
      do: ParseError.fail(:unexpected_block, line, "relativeMetadataData")

    %{s | seen: MapSet.put(s.seen, "relativeMetadataData")}
  end

  def start(s, "relativeMetadataData", "relativeStateVector", _, line) do
    if "relativeStateVector" in s.seen,
      do: ParseError.fail(:unexpected_block, line, "relativeStateVector")

    %{s | seen: MapSet.put(s.seen, "relativeStateVector")}
  end

  def start(s, "body", "userDefinedParameters", _, line) do
    if s.builder.version != "2.0" or length(s.builder.objects) != 1 or
         "userDefinedParameters" in s.seen,
       do: ParseError.fail(:unexpected_block, line, "userDefinedParameters")

    %{s | seen: MapSet.put(s.seen, "userDefinedParameters")}
  end

  def start(s, "data", tag, _, line) when is_map_key(@blocks, tag) do
    order = if s.builder.version == "1.0", do: @wrappers1, else: @wrappers2
    preceding = Enum.take_while(order, &(&1 != tag))

    unless tag in order and Enum.all?(s.wrappers, &(&1 in preceding)),
      do: ParseError.fail(:unexpected_block, line, tag)

    %{s | wrappers: MapSet.put(s.wrappers, tag)}
  end

  def start(s, parent, "COMMENT", _, line) when is_map_key(@blocks, parent) do
    block = @blocks[parent]

    if parent == "relativeStateVector" or (block == :data and MapSet.size(s.wrappers) > 0) or
         map_size(Map.get(s.builder.blocks, block, %{})) > 0 or
         (block == :user and s.builder.user != []),
       do: ParseError.fail(:unexpected_comment, line, "COMMENT")

    s
  end

  def start(s, "userDefinedParameters", "USER_DEFINED", %{"parameter" => _}, _), do: s

  def start(s, parent, key, _, line) when is_map_key(@blocks, parent) do
    block = @blocks[parent]

    unless parent == "relativeStateVector" == key in @relative_vector and
             match?({^block, _, _, _}, Fields.lookup(s.builder.version, key, block)),
           do: ParseError.fail(:unknown_keyword, line, key)

    s
  end

  def start(_, _, key, _, line), do: ParseError.fail(:unexpected_block, line, key)

  def stop(s, "data", tag, _, line)
      when tag in ~w(covarianceMatrixXYZ covarianceMatrixSig3Eigvec3) do
    block = @blocks[tag]

    Orbital.Ccsds.Ndm.Fields.require_fields(
      s.builder.blocks[block] || %{},
      Fields.required("2.0", block),
      line
    )

    s
  end

  def stop(s, _, "relativeStateVector", _, line) do
    Orbital.Ccsds.Ndm.Fields.require_fields(
      s.builder.blocks[:relative] || %{},
      @relative_vector,
      line
    )

    s
  end

  def stop(s, _, "COMMENT", text, _) do
    [_, parent | _] = s.stack
    %{s | builder: Builder.comment(s.builder, @blocks[parent], text)}
  end

  def stop(s, "userDefinedParameters", "USER_DEFINED", text, line) do
    %{
      s
      | builder:
          Builder.field(s.builder, "USER_DEFINED_" <> s.attr["parameter"], text, nil, :user, line)
    }
  end

  def stop(s, parent, key, text, line)
      when is_map_key(@blocks, parent) and not is_map_key(@blocks, key) do
    %{s | builder: Builder.field(s.builder, key, text, s.attr["units"], @blocks[parent], line)}
  end

  def stop(s, _, _, _, _), do: s
end
