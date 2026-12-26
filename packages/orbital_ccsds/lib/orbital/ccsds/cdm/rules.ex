defmodule Orbital.Ccsds.Cdm.Rules do
  @moduledoc false
  alias Orbital.Ccsds.ParseError
  alias Orbital.Ccsds.Ndm.Fields, as: Common

  def user!(version, object_count, name, line) do
    unless version == "2.0" and object_count == 1 and is_binary(name) and
             Regex.match?(~r/\A[A-Z0-9_]+\z/, name),
           do:
             ParseError.fail(
               :unknown_keyword,
               line,
               if(is_binary(name), do: "USER_DEFINED_" <> name, else: "USER_DEFINED")
             )
  end

  def matrix_size?(count), do: count in [21, 28, 36, 45]

  def frames!(first, second, line) do
    for key <- ~w(REF_FRAME ALT_COV_REF_FRAME),
        a = first.metadata[key],
        b = second.metadata[key],
        a != b,
        do: ParseError.fail(:frame_mismatch, line, key)
  end

  def object!(m, extra, version, line) do
    if version == "2.0" do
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
  end

  def alternate!(m, xyz, sigma, line) do
    type = m["ALT_COV_TYPE"]
    if type, do: Common.require_fields(m, ["ALT_COV_REF_FRAME"], line)

    if (m["ALT_COV_REF_FRAME"] && is_nil(type)) || (xyz && type != "XYZ") ||
         (sigma && type != "CSIG3EIGVEC3"),
       do: ParseError.fail(:unexpected_block, line, "ALT_COV_TYPE")

    type
  end

  defp complete!(values, keys, line) do
    if Enum.any?(keys, &Map.has_key?(values, &1)), do: Common.require_fields(values, keys, line)
  end

  def relative!(_, "1.0", _), do: :ok

  def relative!(r, "2.0", line), do: relative!(r, "2.0", line, :strict)

  def relative!(r, "2.0", line, profile) do
    complete!(r, ~w(RELATIVE_POSITION_R RELATIVE_POSITION_T RELATIVE_POSITION_N), line)
    complete!(r, ~w(RELATIVE_VELOCITY_R RELATIVE_VELOCITY_T RELATIVE_VELOCITY_N), line)
    types = String.split(r["SCREEN_TYPE"] || "", ",", trim: true) |> Enum.map(&String.trim/1)
    if "SHAPE" in types, do: Common.require_fields(r, ["SCREEN_VOLUME_SHAPE"], line)

    if Enum.any?(types, &(&1 in ~w(PC PC_MAX))),
      do: Common.require_fields(r, ["SCREEN_PC_THRESHOLD"], line)

    if profile == :strict and r["SCREEN_VOLUME_SHAPE"],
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
