defmodule Orbital.Ccsds.Ocm.Views do
  @moduledoc false
  alias Orbital.Ccsds.{Covariance, Frame, Ocm, Ocm.Layout}
  alias Orbital.Ccsds.Epoch, as: Time
  alias Orbital.Foundation.{Epoch, OrbitElements, StateVector, Utc, Glonass, Vector3}
  alias Orbital.Foundation.Maneuver.{ImpulsiveBurn, FiniteBurn}

  # Civil count labels skip the inserted second. Keep these instants in
  # continuous TAI, including when a relative tag lands on 23:59:60.
  def epoch(msg, tag), do: instant(msg, tag, 0)

  defp instant(msg, tag, offset) do
    scale = msg.metadata["TIME_SYSTEM"]

    {text, dt} =
      if is_binary(tag), do: {tag, offset}, else: {msg.metadata["EPOCH_TZERO"], tag + offset}

    with {:ok, base} <- base(text, scale), do: {:ok, Epoch.add(base, dt)}
  end

  defp base(text, "UTC"), do: Time.to_tai(text)
  defp base(text, "GLONASS"), do: with({:ok, u} <- Glonass.parse(text), do: Glonass.to_tai(u))
  defp base(_, "UT1"), do: {:error, {:unconvertible_time_system, "UT1"}}
  defp base(text, scale), do: Time.to_epoch(text, scale)

  defp select(list, index) do
    case is_integer(index) and index >= 0 and Enum.fetch(list, index) do
      {:ok, b} -> {:ok, b}
      _ -> {:error, :unknown_history}
    end
  end

  defp convert(rows, fun) do
    Enum.reduce_while(rows, {:ok, []}, fn row, {:ok, out} ->
      case fun.(row) do
        {:ok, v} -> {:cont, {:ok, [v | out]}}
        error -> {:halt, error}
      end
    end)
    |> case do
      {:ok, values} -> {:ok, Enum.reverse(values)}
      error -> error
    end
  end

  def states(msg, i, opts) do
    with {:ok, b} <- select(msg.trajectories, i) do
      f = Ocm.effective_fields(msg, b)
      type = f["TRAJ_TYPE"]
      gm = opts[:gm] || (msg.perturbations && msg.perturbations.fields["GM"])

      cond do
        type not in ~w(CARTPV CARTPVA KEPLERIAN) ->
          {:error, {:unsupported_element_set, type}}

        f["ORB_AVERAGING"] != "OSCULATING" ->
          {:error, {:mean_elements, f["ORB_AVERAGING"]}}

        type == "KEPLERIAN" and is_nil(gm) ->
          {:error, :gm_required}

        true ->
          with {:ok, frame} <- Frame.resolve(f["TRAJ_REF_FRAME"], f["CENTER_NAME"], opts) do
            convert(b.rows, fn row ->
              with {:ok, t} <- epoch(msg, elem(row, 0)), do: state(type, row, t, frame, gm)
            end)
          end
      end
    end
  end

  defp state("KEPLERIAN", {_, a, e, i, node, w, v}, t, frame, gm) do
    elements = %{
      semi_major_axis_km: a,
      eccentricity: e,
      inclination_deg: i,
      raan_deg: node,
      argument_of_periapsis_deg: w,
      true_anomaly_deg: v,
      longitude_of_periapsis_deg: node + w,
      argument_of_latitude_deg: w + v,
      true_longitude_deg: node + w + v
    }

    OrbitElements.to_state(elements, gm, epoch: t, frame: frame)
  rescue
    ArithmeticError -> {:error, :invalid_elements}
  end

  defp state(_, row, t, frame, _),
    do:
      {:ok,
       StateVector.new!(
         {elem(row, 1), elem(row, 2), elem(row, 3)},
         {elem(row, 4), elem(row, 5), elem(row, 6)},
         t,
         frame
       )}

  def covariances(msg, i) do
    with {:ok, b} <- select(msg.covariances, i) do
      f = Ocm.effective_fields(msg, b)
      {:ok, Enum.map(b.rows, &{elem(&1, 0), matrix(f["COV_TYPE"], f["COV_ORDERING"], &1)})}
    end
  end

  defp matrix(type, _, row) when type in ["SIG3EIGVEC3", "TSIG3EIGVEC3"] do
    values = tl(Tuple.to_list(row))
    {sigma, axes} = Enum.split(values, length(values) - 9)
    {List.to_tuple(sigma), Enum.map(Enum.chunk_every(axes, 3), &List.to_tuple/1)}
  end

  defp matrix(type, order, row) do
    d = Layout.dimension(type)

    for i <- 0..(d - 1) do
      for j <- 0..(d - 1) do
        a = min(i, j)
        b = max(i, j)

        index =
          case order do
            "LTM" -> div(b * (b + 1), 2) + a
            "UTM" -> a * d - div(a * (a + 1), 2) + b
            "UTMWCC" -> a * d + b
            _ -> b * d + a
          end

        elem(row, index + 1)
      end
    end
  end

  def cartesian_covariances(msg, i) do
    with {:ok, b} <- select(msg.covariances, i) do
      f = Ocm.effective_fields(msg, b)

      if f["COV_TYPE"] == "CARTPV" do
        convert(b.rows, fn row ->
          with {:ok, label} <- label(msg, elem(row, 0)) do
            lower =
              matrix("CARTPV", f["COV_ORDERING"], row)
              |> Enum.with_index(1)
              |> Enum.flat_map(fn {vals, n} -> Enum.take(vals, n) end)

            {:ok,
             %Covariance{
               epoch: label,
               cov_ref_frame: f["COV_REF_FRAME"],
               values: List.to_tuple(lower)
             }}
          end
        end)
      else
        {:error, {:unsupported_covariance_type, f["COV_TYPE"]}}
      end
    end
  end

  defp label(_, t) when is_binary(t), do: {:ok, t}

  defp label(msg, t) do
    with {:ok, e} <- epoch(msg, t),
         {:ok, scale} <- Time.resolve_scale(msg.metadata["TIME_SYSTEM"]) do
      case scale do
        :utc -> with {:ok, u} <- Utc.from_tai(e), do: Utc.format(u)
        :glonass -> with {:ok, u} <- Glonass.from_tai(e), do: Glonass.format(u)
        _ -> {:ok, Time.format(e)}
      end
    end
  end

  def burns(msg, i, opts) do
    with {:ok, b} <- select(msg.maneuvers, i) do
      f = Ocm.effective_fields(msg, b)
      names = Layout.csv(f["MAN_COMPOSITION"])

      convert(Stream.with_index(b.rows), fn {row, j} ->
        values = Map.new(Enum.zip(names, Tuple.to_list(row)))
        burn(msg, elem(row, 0), f, values, "#{f["MAN_ID"]}/#{i}/#{j}", opts)
      end)
    end
  end

  defp burn(msg, t, f, v, id, opts) do
    duration = v["MAN_DURA"] || 0
    frame = f["MAN_REF_FRAME"]

    cond do
      Enum.all?(~w(DV_X DV_Y DV_Z), &Map.has_key?(v, &1)) and duration >= 0 ->
        with {:ok, axes} <- axes(frame, :impulse, opts),
             {:ok, e} <- instant(msg, t, duration / 2) do
          {:ok, ImpulsiveBurn.new!(id, e, {v["DV_X"], v["DV_Y"], v["DV_Z"]}, axes)}
        end

      f["DC_TYPE"] == "CONTINUOUS" and v["THR_INTERP"] != :on and duration > 0 and
          Enum.all?(~w(THR_X THR_Y THR_Z THR_ISP), &Map.has_key?(v, &1)) ->
        with {:ok, axes} <- axes(frame, :finite, opts), {:ok, e} <- epoch(msg, t) do
          direction = {v["THR_X"], v["THR_Y"], v["THR_Z"]}
          thrust = Vector3.norm(direction) * (v["THR_EFFIC"] || 1)
          {:ok, FiniteBurn.new!(id, e, duration, thrust, v["THR_ISP"], direction, axes)}
        end

      true ->
        {:error, :unsupported_maneuver_representation}
    end
  rescue
    _ in [ArgumentError, ArithmeticError] -> {:error, :invalid_maneuver}
  end

  defp axes(label, :impulse, _) when label in ~w(RSW RTN RIC), do: {:ok, :rtn}
  defp axes("TNW", :impulse, _), do: {:ok, :tnw}

  defp axes(label, mode, opts) do
    case String.split(label, "_", parts: 2) do
      [axis, suffix] when suffix == "ROTATING" or (mode == :impulse and suffix == "INERTIAL") ->
        case axis do
          x when x in ~w(RSW RTN RIC) -> {:ok, :rtn}
          "TNW" -> {:ok, :tnw}
          _ -> {:error, :unsupported_maneuver_frame}
        end

      _ ->
        with ^label <- opts[:inertial_frame],
             {:ok, %{orientation: orientation}} when orientation in [:j2000, :gcrs, :icrf] <-
               Frame.resolve(label, opts[:center] || "EARTH", opts) do
          {:ok, :inertial}
        else
          _ -> {:error, :unsupported_maneuver_frame}
        end
    end
  end
end
