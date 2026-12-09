defmodule Orbital.Evidence.TrajectoryComparison do
  @moduledoc """
  Compare time-ordered samples at identical epochs. A series is a map with
  atom keys `:coordinates` and `:rows`. Coordinates describe the frame, time
  scale, origin and units. State rows are `{seconds, [x,y,z], [vx,vy,vz]}`
  in metres and metres per second. Station rows are `{seconds, range_m, elevation_deg}`.
  The caller identifies the executed model and the independent reference.
  """
  alias Orbital.Evidence.TrajectoryComparison.ElapsedPolicy
  alias Orbital.Astro.LocalOrbitalFrame
  alias Orbital.Foundation.{Epoch, Frame, StateVector, Vector3}

  @units %{
    "position_norm" => "m",
    "position_component" => "m",
    "velocity_norm" => "m/s",
    "velocity_component" => "m/s",
    "radial" => "m",
    "in_track" => "m",
    "cross_track" => "m",
    "range" => "m",
    "elevation" => "deg"
  }
  @state ~w(position_norm position_component velocity_norm velocity_component)
  @ric ~w(radial in_track cross_track)
  @station ~w(range elevation)

  def coordinates(frame, scale, origin),
    do: %{
      "frame" => frame,
      "time_scale" => scale,
      "epoch_origin" => origin,
      "position_unit" => "m",
      "velocity_unit" => "m/s"
    }

  def policy(rationale, bounds),
    do: %{
      "kind" => "constant",
      "rationale" => rationale,
      "limits" =>
        Map.new(bounds, fn {key, bound} ->
          {key, %{"bound" => bound, "unit" => Map.fetch!(@units, key)}}
        end)
    }

  def compare(id, reference, observed, run, policy, opts \\ []) do
    ric = Keyword.get(opts, :ric, false)
    c = reference.coordinates

    version = Keyword.get(opts, :version, 1)

    with :ok <- validate_coordinates(c, observed.coordinates),
         :ok <- validate_policy(policy, version),
         :ok <- ElapsedPolicy.validate_origin(policy, reference.rows),
         :ok <- validate_ric(ric, c),
         {:ok, acc} <-
           pairs(
             reference.rows,
             observed.rows,
             nil,
             %{},
             ric && c["frame"],
             growing_limits(policy)
           ) do
      summary =
        Map.new(acc, fn {key, {n, peak, epoch, squares, limiting}} ->
          limit = get_in(policy, ["limits", key, "bound"])

          raw = %{
            "unit" => @units[key],
            "count" => n,
            "max" => peak,
            "worst_epoch_s" => epoch,
            "rms" => :math.sqrt(squares / n),
            "margin" => limit && peak / limit,
            "status" => status(peak, limit)
          }

          {key, if(version == 2, do: ElapsedPolicy.summary(raw, limiting, limit), else: raw)}
        end)

      if valid_quantities?(summary, policy) do
        {:ok,
         %{
           "id" => id,
           "coordinates" => c,
           "run" => run,
           "policy" => policy,
           "quantities" => summary,
           "status" => overall(Map.values(summary))
         }}
      else
        {:error, :invalid_quantities}
      end
    end
  end

  defp validate_coordinates(c, c) do
    case c do
      %{
        "position_unit" => "m",
        "velocity_unit" => "m/s",
        "frame" => f,
        "time_scale" => s,
        "epoch_origin" => o
      }
      when is_binary(f) and is_binary(s) and is_binary(o) ->
        :ok

      _ ->
        {:error, :unsupported_coordinates}
    end
  end

  defp validate_coordinates(_, _), do: {:error, :coordinate_mismatch}

  defp validate_ric(false, _), do: :ok
  defp validate_ric(true, %{"frame" => f}) when f in ["EME2000", "GCRF"], do: :ok
  defp validate_ric(_, _), do: {:error, :unsupported_ric_frame}

  defp validate_policy(p, 1), do: validate_policy(p)

  defp validate_policy(%{"kind" => "linear_in_elapsed_time"} = p, 2),
    do: ElapsedPolicy.validate(p)

  defp validate_policy(p, 2), do: validate_policy(p)
  defp validate_policy(_, _), do: {:error, :invalid_version}

  defp growing_limits(%{"kind" => "linear_in_elapsed_time"} = p), do: p
  defp growing_limits(_), do: nil

  def validate_policy(%{"kind" => "constant", "rationale" => reason, "limits" => limits})
      when is_binary(reason) and byte_size(reason) > 0 and is_map(limits) and map_size(limits) > 0 do
    if Enum.all?(limits, fn
         {key, %{"bound" => n, "unit" => u}} when is_number(n) and n > 0 ->
           key in (@state ++ @station) and @units[key] == u

         _ ->
           false
       end), do: :ok, else: {:error, :invalid_policy}
  end

  def validate_policy(_), do: {:error, :invalid_policy}

  def valid_quantities?(quantities, policy) do
    keys = Map.keys(quantities) |> Enum.sort()
    limits = Map.keys(policy["limits"])

    cond do
      keys == Enum.sort(@station) ->
        Enum.sort(limits) == keys

      keys in [Enum.sort(@state), Enum.sort(@state ++ @ric)] ->
        Enum.all?(limits, &(&1 in @state)) and
          Enum.any?(limits, &String.starts_with?(&1, "position_")) and
          Enum.any?(limits, &String.starts_with?(&1, "velocity_"))

      true ->
        false
    end
  end

  defp pairs([], [], nil, _, _, _), do: {:error, :empty_series}
  defp pairs([], [], _, acc, _, _), do: {:ok, acc}

  defp pairs([{t, r, v} | refs], [{s, p, w} | obs], prev, acc, ric, policy) do
    cond do
      not is_number(t) or t != s ->
        {:error, {:epoch_mismatch, t, s}}

      prev != nil and t <= prev ->
        {:error, {:unordered_epoch, t}}

      true ->
        with {:ok, values} <- residuals(r, v, p, w, ric) do
          updated =
            Enum.reduce(values, acc, fn {key, n}, sums ->
              limiting = policy && ElapsedPolicy.sample(policy, key, t, n)

              next =
                case sums do
                  %{^key => {count, m, at, sq, prior}} ->
                    {count + 1, max(m, n), if(n > m, do: t, else: at), sq + n * n,
                     ElapsedPolicy.worse(prior, limiting)}

                  _ ->
                    {1, n, t, n * n, limiting}
                end

              Map.put(sums, key, next)
            end)

          pairs(refs, obs, t, updated, ric, policy)
        end
    end
  end

  defp pairs(_, _, _, _, _, _), do: {:error, :sample_mismatch}

  defp residuals(r, v, p, w, false)
       when is_number(r) and is_number(v) and is_number(p) and is_number(w),
       do: {:ok, [{"range", abs(p - r)}, {"elevation", abs(w - v)}]}

  defp residuals(r, v, p, w, ric) do
    if Enum.all?([r, v, p, w], fn a -> match?([_, _, _], a) and Enum.all?(a, &is_number/1) end) do
      dr = Vector3.subtract(List.to_tuple(p), List.to_tuple(r))
      dv = Vector3.subtract(List.to_tuple(w), List.to_tuple(v))

      with {:ok, local} <- local_components(ric, r, v, dr) do
        {:ok,
         [
           {"position_norm", Vector3.norm(dr)},
           {"velocity_norm", Vector3.norm(dv)},
           {"position_component", largest_component(dr)},
           {"velocity_component", largest_component(dv)} | local
         ]}
      end
    else
      {:error, :invalid_state}
    end
  end

  def component_errors(expected, observed),
    do: Enum.zip_with(expected, observed, fn a, b -> abs(b - a) end)

  def largest_component({x, y, z}), do: max(abs(x), max(abs(y), abs(z)))
  defp local_components(false, _, _, _), do: {:ok, []}

  defp local_components(name, r, v, dr) do
    frame = if name == "GCRF", do: Frame.gcrf(), else: Frame.earth_inertial_j2000()

    chief =
      StateVector.new!(
        Vector3.scale(List.to_tuple(r), 0.001),
        Vector3.scale(List.to_tuple(v), 0.001),
        Epoch.new!(0),
        frame
      )

    with {:ok, axes} <- LocalOrbitalFrame.prepare(chief, :ric, :inertial) do
      {{a, b, c}, _} = LocalOrbitalFrame.to_local(axes, dr, {0, 0, 0})
      {:ok, [{"radial", abs(a)}, {"in_track", abs(b)}, {"cross_track", abs(c)}]}
    end
  end

  def unit(key), do: @units[key]
  def status(_, nil), do: "diagnostic"
  def status(n, b) when n <= b, do: "pass"
  def status(_, _), do: "fail"

  def overall(records),
    do: if(Enum.any?(records, &(&1["status"] == "fail")), do: "fail", else: "pass")

  def bundle_report(bundle, tool, cases, version \\ 1) do
    sha = fn bytes -> Base.encode16(:crypto.hash(:sha256, bytes), case: :lower) end

    identity = %{
      "manifest_sha256" => sha.(bundle.manifest_bytes),
      "source_sha256" => sha.(bundle.source_manifest_bytes),
      "reference_sha256" => sha.(bundle.reference_bytes)
    }

    files = Map.new(bundle.source_manifest_entries, &{&1.path, &1.sha256})
    report(identity, Map.put(tool, "source_files", files), cases, version)
  end

  def report(bundle, tool, cases, version \\ 1),
    do: %{
      "schema_version" => version,
      "schema_contract" => "reference_trajectory_comparison.v#{version}",
      "bundle" => bundle,
      "reference_tool" => tool,
      "cases" => cases,
      "status" => overall(cases)
    }
end
