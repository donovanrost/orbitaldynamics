defmodule Orbital.Ccsds.Cdm.Producer do
  @moduledoc false
  alias Orbital.Ccsds.{Cdm.Fields, Cdm.Value, Number, ParseError, Syntax.Kvn}

  @optional ~w(RECOMMENDED_OD_SPAN ACTUAL_OD_SPAN OBS_AVAILABLE OBS_USED TRACKS_AVAILABLE TRACKS_USED RESIDUALS_ACCEPTED WEIGHTED_RMS AREA_PC CD_AREA_OVER_MASS CR_AREA_OVER_MASS SEDR)
  @velocity ~w(RELATIVE_VELOCITY_R RELATIVE_VELOCITY_T RELATIVE_VELOCITY_N)

  def parse(s, key, text, unit, {_, _, kind, required}, format, values, line) do
    case interpret(key, text, unit, required, s.version, format, values, line) do
      :standard ->
        {s, Value.parse(kind, text, key, s.version, values, line)}

      {value, evidence} ->
        object = if s.header, do: length(s.objects) + 1
        entry = Map.put(evidence, :object, object)
        {%{s | deviations: [entry | s.deviations]}, value}
    end
  end

  # Check serialized evidence against the same interpretation rules as decoding.
  # Version 1 XML permits the widest set of missing units. The source bytes and
  # exact syntax are checked separately by screening replay.
  def verify(key, token, unit, line)
      when key in @optional or key in @velocity or key == "INTERNATIONAL_DESIGNATOR" do
    {block, _, _, required} = Fields.lookup("1.0", key, nil)

    {text, supplied, format} =
      if unit == "[" and key == "RESIDUALS_ACCEPTED",
        do: {token <> " [", nil, :kvn},
        else: {token, unit, block}

    case interpret(
           key,
           text,
           supplied,
           required,
           "1.0",
           format,
           %{"OBJECT_DESIGNATOR" => token},
           line
         ) do
      {value, evidence} -> {:ok, block, value, evidence}
      :standard -> :error
    end
  rescue
    ParseError -> :error
  end

  def verify(_, _, _, _), do: :error

  defp interpret(key, text, "m", "m/s", _, _, _, line) when key in @velocity do
    value = Number.read(text, line, key)

    {value,
     evidence(
       key,
       line,
       text,
       "m",
       "m/s",
       :velocity_unit_label,
       :unit_relabelled_direction_unverified
     )}
  end

  defp interpret("RESIDUALS_ACCEPTED" = key, text, nil, "%", version, :kvn, values, line) do
    unless String.ends_with?(text, " ["), do: ParseError.fail(:invalid_unit, line, key)
    token = Kvn.trim_padding(binary_part(text, 0, byte_size(text) - 1))
    value = Value.parse(:number, token, key, version, values, line)
    {value, evidence(key, line, token, "[", "%", :truncated_unit, :table_unit)}
  end

  defp interpret(key, text, unit, required, version, format, values, line) do
    Value.unit!(key, unit, required, version, format, line)

    cond do
      text == "NaN" and key in @optional ->
        {nil, evidence(key, line, text, unit, nil, :nan_placeholder, :absent)}

      key == "INTERNATIONAL_DESIGNATOR" and version == "1.0" and
          (text in ["NONE", "NaN"] or
             (text == values["OBJECT_DESIGNATOR"] and Regex.match?(~r/\A[0-9]+\z/, text))) ->
        {"UNKNOWN", evidence(key, line, text, unit, nil, :designator_grammar, :unknown)}

      key in ["CD_AREA_OVER_MASS", "SEDR"] and match?("-" <> _, text) ->
        value = Number.read(text, line, key)

        if value < 0,
          do:
            {value, evidence(key, line, text, unit, required, :negative_solved_for, :kept_signed)},
          else: :standard

      true ->
        :standard
    end
  end

  defp evidence(key, line, text, unit, interpreted, kind, action) do
    %{
      kind: kind,
      keyword: key,
      line: line,
      supplied: text,
      supplied_unit: unit,
      interpreted_unit: interpreted,
      interpretation: action
    }
  end
end
