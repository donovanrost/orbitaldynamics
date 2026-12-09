defmodule Orbital.Ccsds.Adm.Layout do
  @moduledoc false
  alias Orbital.Ccsds.{Adm.Fields, ParseError}

  @blocks %{
    "QUAT" => "quaternionState",
    "EULER" => "eulerAngleState",
    "SPIN" => "spin",
    "ANGVEL" => "angularVelocity",
    "INERTIA" => "inertia",
    "MAN" => "maneuverParameters"
  }
  @legacy Map.merge(@blocks, %{
            "EULER" => "eulerElementsThree",
            "SPIN" => "eulerElementsSpin",
            "INERTIA" => "spacecraftParameters"
          })
          |> Map.delete("ANGVEL")
  @types %{
    "QUATERNION" => "quaternionEphemeris",
    "QUATERNION/DERIVATIVE" => "quaternionDerivative",
    "QUATERNION/ANGVEL" => "quaternionAngVel",
    "QUATERNION/RATE" => "quaternionEulerRate",
    "EULER_ANGLE" => "eulerAngle",
    "EULER_ANGLE/DERIVATIVE" => "eulerAngleDerivative",
    "EULER_ANGLE/RATE" => "eulerAngleRate",
    "EULER_ANGLE/ANGVEL" => "eulerAngleAngVel",
    "SPIN" => "spin",
    "SPIN/NUTATION" => "spinNutation",
    "SPIN/NUTATION_MOM" => "spinNutationMom"
  }
  def blocks("1.0"), do: @legacy
  def blocks("2.0"), do: @blocks
  def row_tag("QUATERNION", "1.0"), do: "quaternionState"
  def row_tag(type, _), do: Map.fetch!(@types, type)

  def container?(tag),
    do:
      tag in unquote(
        Map.values(@types) ++
          Map.values(@blocks) ++
          Map.values(@legacy) ++
          ~w(header metadata attitudeState quaternion quaternionDot quaternionRate angVel rotationAngles rotationRates)
      )

  def group(k, _, _) when k in ~w(Q1 Q2 Q3 QC), do: "quaternion"

  def group(k, v, _) when k in ~w(Q1_DOT Q2_DOT Q3_DOT QC_DOT),
    do: if(v == "1.0", do: "quaternionRate", else: "quaternionDot")

  def group(k, "1.0", _) when k in ~w(X_ANGLE Y_ANGLE Z_ANGLE), do: "rotationAngles"
  def group(k, "1.0", _) when k in ~w(X_RATE Y_RATE Z_RATE), do: "rotationRates"
  def group(k, _, "QUATERNION/ANGVEL") when k in ~w(ANGVEL_X ANGVEL_Y ANGVEL_Z), do: "angVel"
  def group(_, _, _), do: nil

  # Convert a block or a row into ordered field pairs, checking wrapper identity and units.
  def flatten(children, v, type, line) do
    Enum.flat_map(children, fn
      {wrapper, _, items} when is_list(items) ->
        size = if wrapper in ~w(quaternion quaternionDot quaternionRate), do: 4, else: 3
        unless length(items) == size, do: ParseError.fail(:invalid_block, line, wrapper)

        items
        |> Enum.with_index(1)
        |> Enum.map(fn
          {{tag, attrs, text}, i} when is_binary(text) ->
            key =
              case wrapper do
                "rotationAngles" -> rotation_key!(tag, attrs, "angle", i, line)
                "rotationRates" -> rotation_key!(tag, attrs, "rate", i, line)
                _ -> tag
              end

            unless group(key, v, type) == wrapper,
              do: ParseError.fail(:unexpected_block, line, wrapper)

            verify_unit(key, attrs, line)
            {key, xml_value(key, text)}

          _ ->
            ParseError.fail(:unexpected_block, line, wrapper)
        end)

      {key, attrs, text} ->
        if group(key, v, type), do: ParseError.fail(:missing_block, line, key)
        verify_unit(key, attrs, line)
        [{key, xml_value(key, text)}]
    end)
  end

  # XML Schema double permits trailing decimal points, including the Annex G-12 angles.
  defp xml_value(key, text) when is_binary(text) do
    if Fields.unit(key) != nil or key in ~w(Q1 Q2 Q3 QC) do
      if String.ends_with?(text, "."), do: text <> "0", else: text
    else
      text
    end
  end

  defp rotation_key!(tag, attrs, name, i, line) do
    unless i in 1..3 and tag == "rotation#{i}" and is_binary(attrs[name]),
      do: ParseError.fail(:invalid_value, line, tag)

    attrs[name]
  end

  defp verify_unit(k, attrs, line) do
    if attrs["units"] && attrs["units"] != Fields.unit(k),
      do: ParseError.fail(:invalid_unit, line, k)
  end
end
