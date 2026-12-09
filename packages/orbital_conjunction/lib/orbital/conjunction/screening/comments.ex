defmodule Orbital.Conjunction.Screening.Comments do
  @moduledoc false
  @dcp %{
    "DCP Density Forecast Uncertainty" => {:density, "", 1},
    "DCP Sensitivity Vector RTN Pos" => {:position, "m", 3},
    "DCP Sensitivity Vector RTN Vel" => {:velocity, "m/s", 3}
  }
  @sds Map.merge(@dcp, %{
         "Operator Hard Body Radius" => {:operator, "m", 1},
         "Covariance Scale Factor" => {:scale, "", 1},
         "Exclusion Volume Radius" => {:exclusion, "m", 1}
       })
  @cara Map.merge(@dcp, %{
          "COVARIANCE_SCALE_FACTOR" => {:scale, "", 1},
          "EXCLUSION_VOLUME_RADIUS" => {:exclusion, "m", 1},
          "HBR" => {:combined, "m", 1}
        })
  def read(comments, profile, relative?) do
    labels =
      case profile do
        "sds_annex_c" -> @sds
        "cara" -> @cara
        _ -> %{}
      end

    evidence =
      for {block, lines} <- Enum.sort(comments),
          line <- lines,
          [label | rest] = String.split(line, "=", parts: 2),
          {key, unit, count} <- List.wrap(labels[String.trim(label)]),
          relative? == (key == :combined) do
        value = parse(rest, unit, count, key)

        %{
          "field" => Atom.to_string(key),
          "profile" => profile,
          "block" => to_string(block),
          "line" => line,
          "value" => value
        }
      end

    groups = Enum.group_by(evidence, & &1["field"])
    values = for {field, [%{"value" => v}]} <- groups, v != nil, into: %{}, do: {field, v}
    flags = for {_, rows} <- groups, flag <- warnings(rows), do: flag
    {values, evidence, flags}
  end

  defp warnings(rows) do
    for {flag, true} <- [
          {"malformed_comment", Enum.any?(rows, &is_nil(&1["value"]))},
          {"conflicting_comment", length(rows) > 1},
          {"covariance_scale_factor_not_unity",
           Enum.any?(
             rows,
             &(&1["field"] == "scale" and is_number(&1["value"]) and &1["value"] != 1)
           )}
        ],
        do: flag
  end

  defp parse([rhs], unit, count, key) do
    parts = rhs |> String.trim() |> String.split()
    {numbers, suffix} = Enum.split(parts, count)

    with true <- length(numbers) == count,
         true <-
           suffix == [] or (unit != "" and suffix == ["[#{unit}]"]) or
             (unit == "m/s" and suffix == ["[m/sec]"]),
         parsed = Enum.map(numbers, &Float.parse/1),
         true <- Enum.all?(parsed, &match?({_, ""}, &1)),
         values = Enum.map(parsed, &elem(&1, 0)),
         true <- count == 3 or hd(values) >= 0 do
      if key in [:position, :velocity], do: values, else: hd(values)
    else
      _ -> nil
    end
  end

  defp parse(_, _, _, _), do: nil
end
