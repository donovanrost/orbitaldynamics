defmodule Orbital.OrbitData.Ccsds do
  @moduledoc false
  alias Orbital.Ccsds.{Oem, Omm, Opm}

  def read(source, mod, opts \\ []) do
    with {:ok, message} <- mod.decode(source, opts) do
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

  defp project(msg, seg, format) do
    key =
      case msg do
        %Opm{} -> "CCSDS_OPM_VERS"
        %Omm{} -> "CCSDS_OMM_VERS"
        %Oem{} -> "CCSDS_OEM_VERS"
      end

    header = %{
      key => msg.header.version,
      "CREATION_DATE" => msg.header.creation_date,
      "ORIGINATOR" => msg.header.originator
    }

    fields =
      Enum.reduce(
        Map.values(Map.get(seg, :blocks, %{})),
        Map.merge(header, seg.metadata),
        &Map.merge/2
      )

    with {:ok, covariance} <- covariance(seg.covariances) do
      {:ok,
       %{
         fields: fields,
         deviations: Map.get(msg, :deviations, []),
         format: format,
         segment: seg,
         covariance: covariance,
         samples: Map.get(seg, :states)
       }}
    end
  end

  def sample(samples, index) do
    {:ok, row} = Oem.History.fetch(samples, index)
    [epoch, x, y, z, vx, vy, vz | _] = Tuple.to_list(row)
    %{"epoch" => epoch, "position_km" => [x, y, z], "velocity_km_s" => [vx, vy, vz]}
  end

  defp covariance(%Oem.History{count: 0}), do: {:ok, nil}
  defp covariance(%Oem.History{count: 1} = covs), do: Oem.History.fetch(covs, 0)
  defp covariance([]), do: {:ok, nil}
  defp covariance([cov]), do: {:ok, cov}
  defp covariance(_), do: {:error, {:unsupported_field, "oem_covariance_segment"}}
end
