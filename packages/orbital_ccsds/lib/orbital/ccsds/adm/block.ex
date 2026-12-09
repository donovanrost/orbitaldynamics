defmodule Orbital.Ccsds.Adm.Block do
  @moduledoc "An APM logical block. Ordered field pairs preserve repeated Euler axes."
  alias Orbital.Ccsds.{Adm.Fields, ParseError}
  defstruct [:type, fields: [], comments: []]
  @names ~w(QUAT EULER ANGVEL SPIN INERTIA MAN)
  def names, do: @names

  def validate_order!(blocks, version, line) do
    types = Enum.map(blocks, & &1.type)

    unless Enum.sort_by(types, &Enum.find_index(@names, fn t -> t == &1 end)) == types,
      do: ParseError.fail(:invalid_block, line, "data")

    if version == "1.0" do
      # ADM edition 1, Table 3-3 requires the initial quaternion. Section 3.2.6.6 requires inertia with maneuvers.
      unique = Enum.reject(types, &(&1 == "MAN"))

      unless List.first(types) == "QUAT" and unique == Enum.uniq(unique) and
               ("MAN" not in types or "INERTIA" in types),
             do: ParseError.fail(:invalid_block, line, "data")
    end
  end

  def legacy_type(key) do
    cond do
      String.starts_with?(key, ["Q_", "Q1", "Q2", "Q3", "QC"]) -> "QUAT"
      String.starts_with?(key, ["EULER_", "RATE_FRAME", "X_", "Y_", "Z_"]) -> "EULER"
      String.starts_with?(key, ["SPIN_", "NUTATION"]) -> "SPIN"
      String.starts_with?(key, "I") -> "INERTIA"
      String.starts_with?(key, "MAN_") -> "MAN"
      true -> nil
    end
  end

  def validate!(block, v, line) do
    keys = Enum.map(block.fields, &elem(&1, 0))
    values = Map.new(block.fields)
    {required, optional} = grammar(block.type, v, keys, values, line)
    unless keys == required ++ optional, do: ParseError.fail(:invalid_block, line, block.type)
    block
  end

  defp endpoints(_, "2.0"), do: ~w(REF_FRAME_A REF_FRAME_B)
  defp endpoints(type, "1.0"), do: Enum.map(~w(FRAME_A FRAME_B DIR), &(type <> "_" <> &1))
  defp group(keys, group), do: if(Enum.any?(group, &(&1 in keys)), do: group, else: [])

  defp grammar("QUAT", v, keys, _, _) do
    q = Fields.quaternion(if(v == "1.0" and Enum.at(keys, 3) == "QC", do: "FIRST"))
    {endpoints("Q", v) ++ q, group(keys, Fields.dots(q))}
  end

  defp grammar("EULER", "2.0", keys, values, line) do
    Fields.sequence!(values["EULER_ROT_SEQ"], "2.0", line)

    {endpoints(nil, "2.0") ++ ["EULER_ROT_SEQ"] ++ Fields.angles(),
     group(keys, Fields.dots(Fields.angles()))}
  end

  defp grammar("EULER", "1.0", keys, values, line) do
    axes = Fields.sequence!(values["EULER_ROT_SEQ"], "1.0", line)
    angles = group(keys, Enum.map(axes, &(&1 <> "_ANGLE")))
    rates = group(keys, Enum.map(axes, &(&1 <> "_RATE")))
    if angles ++ rates == [], do: ParseError.fail(:missing_keyword, line, "EULER")

    if values["RATE_FRAME"],
      do: Fields.choice!(values, "RATE_FRAME", ~w(EULER_FRAME_A EULER_FRAME_B), line)

    {Enum.filter(endpoints("EULER", "1.0"), &(&1 in keys)) ++
       ["EULER_ROT_SEQ"] ++ group(keys, ["RATE_FRAME"]), angles ++ rates}
  end

  defp grammar("ANGVEL", "2.0", _, _, _),
    do: {endpoints(nil, "2.0") ++ ["ANGVEL_FRAME"] ++ Fields.angvel(), []}

  defp grammar("SPIN", v, keys, _, line) do
    nut = group(keys, Fields.nutation())
    mom = group(keys, Fields.momentum())

    if v == "2.0" and length(nut) + length(mom) != 3,
      do: ParseError.fail(:invalid_block, line, "SPIN")

    {endpoints("SPIN", v) ++ Fields.spin(), nut ++ if(v == "2.0", do: mom, else: [])}
  end

  defp grammar("INERTIA", "2.0", _, _, _), do: {~w(INERTIA_REF_FRAME IXX IYY IZZ IXY IXZ IYZ), []}

  defp grammar("INERTIA", "1.0", _, _, _), do: {~w(INERTIA_REF_FRAME I11 I22 I33 I12 I13 I23), []}

  defp grammar("MAN", v, keys, _, _) do
    torque =
      if v == "2.0",
        do: ~w(MAN_TOR_X MAN_TOR_Y MAN_TOR_Z),
        else: ~w(MAN_TOR_1 MAN_TOR_2 MAN_TOR_3)

    {~w(MAN_EPOCH_START MAN_DURATION MAN_REF_FRAME) ++ torque,
     if(v == "2.0", do: group(keys, ["MAN_DELTA_MASS"]), else: [])}
  end

  defp grammar(type, _, _, _, line), do: ParseError.fail(:unexpected_block, line, type)

  def value(key, text, unit, scale, line) do
    if unit && unit != Fields.unit(key), do: ParseError.fail(:invalid_unit, line, key)

    cond do
      Fields.unit(key) != nil or key in ~w(Q1 Q2 Q3 QC) ->
        n = Fields.number(text, key, line)

        if (key == "MAN_DELTA_MASS" and n > 0) or (key == "NUTATION_PER" and n <= 0) or
             (key == "MAN_DURATION" and n < 0),
           do: ParseError.fail(:invalid_value, line, key)

        n

      key == "MAN_EPOCH_START" ->
        Fields.epoch(text, scale, line, key)
        text

      String.ends_with?(key, "_DIR") and text not in ~w(A2B B2A) ->
        ParseError.fail(:invalid_value, line, key)

      text == "" ->
        ParseError.fail(:invalid_value, line, key)

      true ->
        text
    end
  end
end
