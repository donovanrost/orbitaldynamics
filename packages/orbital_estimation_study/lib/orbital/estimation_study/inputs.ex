defmodule Orbital.EstimationStudy.Inputs do
  @moduledoc false
  alias Orbital.Astro.InputIntegrity
  alias Orbital.Estimation.GNSS
  alias Orbital.Foundation.{Epoch, Frame}

  def load(files, base, refs \\ %{})

  def load(files, base, refs) when is_list(files) and files != [] do
    with {:ok, groups} <- traverse(files, &load_file(&1, base, refs)) do
      {rows, pins} = Enum.unzip(groups)
      {:ok, :lists.append(rows), pins}
    end
  end

  def load(_, _, _), do: {:error, :measurement_files_required}

  defp load_file(%{"tracking_input" => input, "noise" => noise} = file, _, refs)
       when is_map(noise) and
              (map_size(file) == 2 or
                 (map_size(file) == 3 and is_number(:erlang.map_get("km_per_ru", file)) and
                    :erlang.map_get("km_per_ru", file) > 0)) do
    sigmas =
      Map.new(
        [:range, :range_rate, :azel, :radec, :integrated_rate, :integrated_frequency],
        &{&1, noise[to_string(&1)]}
      )

    with {:ok, rows, pin} <-
           Orbital.EstimationStudy.TrackingInput.load(input, sigmas, refs,
             km_per_ru: file["km_per_ru"]
           ),
         do: {:ok, {rows, pin}}
  end

  defp load_file(%{"format" => "gnss", "path" => path, "sha256" => hash} = file, base, _)
       when is_binary(path) do
    with {:ok, %{bytes: bytes}} <-
           InputIntegrity.verify_file(Path.expand(path, base), %{"sha256" => hash}),
         {:ok, rows} <- gnss(bytes),
         do: {:ok, {rows, Map.take(file, ~w(path sha256 format))}}
  end

  defp load_file(_, _, _), do: {:error, :invalid_measurement_file}

  defp gnss(bytes) do
    with {:ok, %{"fixes" => rows}} when is_list(rows) <- JSON.decode(bytes) do
      traverse(rows, &fix/1)
    else
      _ -> {:error, :invalid_gnss_file}
    end
  end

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
      do: {:ok, Orbital.Foundation.Matrix.diagonal(Enum.map(sig, &(&1 * &1)))},
      else: {:error, :invalid_sigma}
  end

  defp covariance(_, _), do: {:error, :missing_covariance}

  defdelegate epoch(map), to: Epoch, as: :from_map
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
