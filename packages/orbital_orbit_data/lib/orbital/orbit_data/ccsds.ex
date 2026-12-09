defmodule Orbital.OrbitData.Ccsds do
  @moduledoc false
  alias Orbital.Ccsds.{Oem, Omm, Opm}
  alias Orbital.OrbitData.Covariance

  def read(source, mod) do
    with {:ok, message} <- mod.decode(source) do
      case message.segments do
        [segment] -> project(message, segment, format(source, mod))
        _ -> {:error, {:unsupported_field, "oem_metadata_segment"}}
      end
    end
  end

  defp format(source, mod) do
    syntax =
      if String.starts_with?(
           source |> String.trim_leading("\uFEFF") |> String.trim_leading(),
           "<"
         ), do: "xml", else: "kvn"

    prefix = %{Oem => "ccsds_oem", Opm => "ccsds_opm", Omm => "ccsds_omm"}
    Map.fetch!(prefix, mod) <> "_" <> syntax
  end

  defp fields(msg, segment, format, key) do
    h = msg.header

    base = %{
      key => h.version,
      "CREATION_DATE" => h.creation_date,
      "ORIGINATOR" => h.originator,
      "__INPUT_FORMAT__" => format
    }

    segment.blocks
    |> Map.values()
    |> Enum.reduce(Map.merge(base, segment.metadata), &Map.merge/2)
    |> strings()
  end

  defp strings(map), do: Map.new(map, fn {k, v} -> {k, to_string(v)} end)
  defp covariance([], _), do: {:ok, %{}}

  defp covariance([cov], frame) do
    values =
      Map.new(Covariance.components(), fn {row, col, key} ->
        n = elem(cov.values, div(row * (row + 1), 2) + col)
        unit = cov.units[key]
        {key, if(unit, do: "#{n} [#{unit}]", else: to_string(n))}
      end)

    map = Map.put(values, "COV_REF_FRAME", cov.cov_ref_frame || frame)
    {:ok, if(cov.epoch, do: Map.put(map, "EPOCH", cov.epoch), else: map)}
  end

  defp covariance(_, _), do: {:error, {:unsupported_field, "oem_covariance_segment"}}

  defp project(%Oem{} = msg, seg, format) do
    with {:ok, cov} <- covariance(seg.covariances, seg.metadata["REF_FRAME"]) do
      samples =
        Enum.map(seg.samples, fn row ->
          [epoch, x, y, z, vx, vy, vz | _] = Tuple.to_list(row)
          %{"epoch" => epoch, "position_km" => [x, y, z], "velocity_km_s" => [vx, vy, vz]}
        end)

      {:ok,
       %{
         fields: fields(msg, seg, format, "CCSDS_OEM_VERS"),
         samples: samples,
         covariance_fields: cov
       }}
    end
  end

  defp project(%Opm{} = msg, seg, format) do
    with {:ok, cov} <- covariance(seg.covariances, seg.metadata["REF_FRAME"]) do
      fields = fields(msg, seg, format, "CCSDS_OPM_VERS") |> Map.merge(cov)

      {:ok,
       Map.put(fields, "__OPM_MANEUVER_BLOCKS__", Enum.map(seg.maneuvers, &strings(&1.fields)))}
    end
  end

  defp project(%Omm{} = msg, seg, format), do: {:ok, fields(msg, seg, format, "CCSDS_OMM_VERS")}
end
