defmodule Orbital.Attitude.Acm do
  @moduledoc """
  Import one zero-based ACM history as a sampled attitude profile.

  An omitted CENTER_NAME defaults to EARTH. UTC and GLONASS histories use a
  continuous TAI timeline so relative offsets and absolute labels agree across
  leap seconds. Other supported scales retain their original coordinates.
  """
  alias Orbital.Attitude.{Hermite, Profile}
  alias Orbital.Ccsds.Acm
  alias Orbital.Foundation.{Epoch, Frame, Quaternion}

  def decode(bytes, index \\ 0) do
    with {:ok, msg} <- Acm.decode(bytes), do: from_message(msg, index)
  end

  def from_message(msg, index \\ 0) do
    with {:ok, view} <- Acm.attitudes(msg, index),
         {:ok, frame} <- frame(msg.metadata["CENTER_NAME"] || "EARTH", view.frame_a),
         :ok <- body(view.frame_b_class),
         {:ok, scale, rows} <- samples(msg, view.samples),
         :ok <- Hermite.spacing(rows) do
      {:ok, Profile.new!(frame, scale, [Profile.sampled(rows)])}
    end
  end

  defp frame("EARTH", "EME2000"), do: {:ok, Frame.earth_inertial_j2000()}
  defp frame("EARTH", "GCRF"), do: {:ok, Frame.gcrf()}
  defp frame("MOON", "ICRF"), do: {:ok, Frame.moon_icrf()}
  defp frame("MOON", "EME2000"), do: {:ok, Frame.moon_eme2000()}
  defp frame(_, _), do: {:error, :unsupported_reference_frame}
  defp body(:spacecraft_body), do: :ok
  defp body(_), do: {:error, :unsupported_body_frame}

  defp samples(msg, [{first, _, _} | _] = samples) do
    with {:ok, base} <- Acm.epoch(msg, if(is_number(first), do: 0.0, else: first)) do
      Enum.reduce_while(samples, [], fn {tag, q, rate}, rows ->
        with {:ok, w} <- spatial(q, rate), {:ok, t} <- instant(msg, base, tag) do
          {:cont, [{Epoch.to_seconds(t), q, w} | rows]}
        else
          error -> {:halt, error}
        end
      end)
      |> case do
        rows when is_list(rows) -> {:ok, base.scale, Enum.reverse(rows)}
        error -> error
      end
    end
  end

  defp samples(_, []), do: {:error, :insufficient_attitude_samples}

  defp instant(_, base, tag) when is_number(tag), do: {:ok, Epoch.add(base, tag)}
  defp instant(msg, _, tag), do: Acm.epoch(msg, tag)
  defp spatial(q, {:reported, _, w}), do: {:ok, Quaternion.rotate(q, w)}
  defp spatial(_, {:derived, _, w}), do: {:ok, w}
  defp spatial(_, _), do: {:error, :angular_velocity_required}
end
