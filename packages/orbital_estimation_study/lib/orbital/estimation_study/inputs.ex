defmodule Orbital.EstimationStudy.Inputs do
  @moduledoc false
  alias Orbital.Astro.InputIntegrity
  alias Orbital.Estimation.{GNSS, Tdm}
  alias Orbital.Foundation.{Epoch, Frame, SurfaceSite}

  def load(files, base) when is_list(files) and files != [] do
    Enum.reduce_while(files, {:ok, [], []}, fn file, {:ok, groups, pins} ->
      with %{"path" => path, "sha256" => hash, "format" => format} when is_binary(path) <- file,
           {:ok, %{bytes: bytes}} <-
             InputIntegrity.verify_file(Path.expand(path, base), %{"sha256" => hash}),
           {:ok, rows} <- parse(format, bytes, file) do
        {:cont, {:ok, [rows | groups], [Map.take(file, ~w(path sha256 format)) | pins]}}
      else
        {:error, _} = e -> {:halt, e}
        _ -> {:halt, {:error, :invalid_measurement_file}}
      end
    end)
    |> case do
      {:ok, groups, pins} -> {:ok, groups |> Enum.reverse() |> List.flatten(), Enum.reverse(pins)}
      e -> e
    end
  end

  def load(_, _), do: {:error, :measurement_files_required}

  defp parse("gnss", bytes, _) do
    with {:ok, %{"fixes" => rows}} when is_list(rows) <- JSON.decode(bytes) do
      traverse(rows, &fix/1)
    else
      _ -> {:error, :invalid_gnss_file}
    end
  end

  defp parse("tdm", bytes, opts) do
    with {:ok, tdm} <- Orbital.Ccsds.Tdm.decode(bytes),
         %{} = sites <- opts["stations"],
         %{} = noise <- opts["noise"] do
      stations =
        Map.new(sites, fn {id, s} ->
          {id,
           SurfaceSite.new!(id, Map.fetch!(s, "latitude_deg"), Map.fetch!(s, "longitude_deg"),
             altitude_km: Map.get(s, "altitude_km", 0),
             minimum_elevation_deg: Map.get(s, "minimum_elevation_deg", 0)
           )}
        end)

      allowed = [:range, :range_rate, :azel, :radec, :integrated_rate]
      noise = Map.new(allowed, &{&1, noise[to_string(&1)]})

      config = [
        spacecraft: opts["spacecraft"],
        noise: noise,
        scaling: %{"half" => :half, "round_trip" => :round_trip}[opts["scaling"]]
      ]

      traverse(Enum.with_index(tdm.segments), fn {segment, index} ->
        with {:ok, rows} <- Tdm.measurements(segment, stations, config),
             do: {:ok, Enum.map(rows, &%{&1 | track_id: "#{opts["sha256"]}/#{index}"})}
      end)
    else
      {:error, _} = e -> e
      _ -> {:error, :invalid_tdm_file}
    end
  end

  defp parse(_, _, _), do: {:error, :unknown_measurement_format}

  defp fix(%{"epoch" => epoch, "frame" => frame, "value" => value, "units" => units} = row)
       when is_list(value) do
    n = length(value)

    with true <- n in [3, 6] and units == Enum.take(~w(km km km km/s km/s km/s), n),
         {:ok, t} <- epoch(epoch),
         {:ok, f} <- frame(frame),
         {:ok, cov} <- covariance(row, n) do
      {:ok,
       %GNSS{
         epoch: t,
         frame: f,
         value: value,
         covariance: cov,
         id: row["id"],
         track_id: row["track_id"],
         enabled: Map.get(row, "enabled", true)
       }}
    else
      false -> {:error, :invalid_gnss_units}
      e -> e
    end
  end

  defp fix(_), do: {:error, :invalid_gnss_row}

  defp covariance(%{"covariance" => p}, _) when is_list(p), do: {:ok, p}

  defp covariance(%{"sigma" => sig}, n) when is_list(sig) and length(sig) == n do
    if Enum.all?(sig, &(is_number(&1) and &1 > 0)),
      do: {:ok, Orbital.Estimation.Filter.Algebra.diagonal(Enum.map(sig, &(&1 * &1)))},
      else: {:error, :invalid_sigma}
  end

  defp covariance(_, _), do: {:error, :missing_covariance}

  def epoch(%{"seconds_since_j2000" => s, "scale" => label}) when is_number(s) do
    with {:ok, scale} <- Epoch.parse_scale(label), do: {:ok, Epoch.new!(s, scale)}
  end

  def epoch(_), do: {:error, :invalid_epoch}
  def frame("eci_j2000"), do: {:ok, Frame.earth_inertial_j2000()}
  def frame("gcrf"), do: {:ok, Frame.gcrf()}
  def frame("itrf"), do: {:ok, Frame.itrf()}
  def frame(_), do: {:error, :invalid_frame}

  def traverse(rows, fun) do
    Enum.reduce_while(rows, {:ok, []}, fn item, {:ok, acc} ->
      case fun.(item) do
        {:ok, v} -> {:cont, {:ok, [v | acc]}}
        error -> {:halt, error}
      end
    end)
    |> case do
      {:ok, rev} -> {:ok, Enum.reverse(rev)}
      e -> e
    end
  end
end
