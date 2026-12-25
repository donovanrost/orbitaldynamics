defmodule Orbital.Ccsds.Opm do
  @moduledoc "A CCSDS OPM message in native units."
  alias Orbital.Ccsds.Odm.Codec
  defstruct header: %Orbital.Ccsds.Header{}, segments: []
  def decode(bytes, _opts \\ []), do: Codec.decode(bytes, :opm)
  def encode(%__MODULE__{} = msg, opts \\ []), do: Codec.encode(:opm, msg, opts, false)
  def encode_to_iodata(%__MODULE__{} = msg, opts \\ []), do: Codec.encode(:opm, msg, opts, true)

  @doc """
  Converts a decoded impulsive maneuver block using the segment's time and
  reference-frame metadata. Supply `:isp_s`, or `:derive_isp` and
  `:pre_burn_mass_kg` to infer specific impulse from the recorded mass loss.
  """
  def to_burn(%{fields: %{"MAN_DURATION" => d}}, _, _, _) when is_number(d) and d > 0,
    do: {:error, :finite_maneuver_direction_law_unspecified}

  def to_burn(%{fields: fields}, %{"TIME_SYSTEM" => scale, "REF_FRAME" => frame}, id, opts) do
    with true <- fields["MAN_DURATION"] == 0,
         {:ok, epoch} <- Orbital.Ccsds.Epoch.to_epoch(fields["MAN_EPOCH_IGNITION"], scale),
         {:ok, axes} <- axes(fields["MAN_REF_FRAME"], frame),
         dv = {fields["MAN_DV_1"], fields["MAN_DV_2"], fields["MAN_DV_3"]},
         {:ok, isp} <- specific_impulse(opts, fields, dv) do
      {:ok, Orbital.Foundation.Maneuver.ImpulsiveBurn.new!(id, epoch, dv, axes, isp_s: isp)}
    else
      false -> {:error, :invalid_maneuver}
      error -> error
    end
  rescue
    ArgumentError -> {:error, :invalid_maneuver}
    ArithmeticError -> {:error, :invalid_maneuver_mass}
  end

  defp axes(label, _) when label in ["RSW", "RTN", "RIC"], do: {:ok, :rtn}
  defp axes("TNW", _), do: {:ok, :tnw}
  defp axes(frame, frame), do: {:ok, :inertial}
  defp axes(_, _), do: {:error, :unsupported_maneuver_frame}

  defp specific_impulse(opts, fields, dv) do
    if opts[:derive_isp] do
      m = opts[:pre_burn_mass_kg]
      loss = fields["MAN_DELTA_MASS"]

      if is_number(m) and is_number(loss) and loss < 0 and m + loss > 0 and opts[:isp_s] == nil do
        {:ok, 1000 * Orbital.Foundation.Vector3.norm(dv) / (9.80665 * :math.log(m / (m + loss)))}
      else
        {:error, :invalid_maneuver_mass}
      end
    else
      {:ok, opts[:isp_s]}
    end
  end

  @doc """
  Builds an OPM block from an impulse. Supply pre-burn mass for an Isp-based
  mass loss, or the measured negative `:delta_mass_kg` for a burn without Isp.
  """
  def from_burn(%Orbital.Foundation.Maneuver.ImpulsiveBurn{} = b, metadata, opts) do
    {x, y, z} = b.delta_v_km_s

    with {:ok, scale} <- Orbital.Ccsds.Epoch.resolve_scale(metadata["TIME_SYSTEM"]),
         true <- scale == b.epoch.scale,
         {:ok, frame} <- frame_label(b.axes, metadata["REF_FRAME"], metadata["CENTER_NAME"], opts),
         {:ok, dm} <- mass_change(b, opts) do
      {:ok,
       %{
         comments: [],
         fields: %{
           "MAN_EPOCH_IGNITION" => Orbital.Ccsds.Epoch.format(b.epoch),
           "MAN_DURATION" => 0.0,
           "MAN_DELTA_MASS" => dm,
           "MAN_REF_FRAME" => frame,
           "MAN_DV_1" => x,
           "MAN_DV_2" => y,
           "MAN_DV_3" => z
         }
       }}
    else
      false -> {:error, :maneuver_epoch_scale}
      error -> error
    end
  end

  defp frame_label(%Orbital.Foundation.Frame{} = axes, label, center, opts) do
    case Orbital.Ccsds.Frame.resolve(label, center, opts) do
      {:ok, ^axes} -> {:ok, label}
      _ -> {:error, :unsupported_maneuver_frame}
    end
  end

  defp frame_label(:inertial, frame, _, _), do: {:ok, frame}
  defp frame_label(axes, _, _, _) when axes in [:ric, :rtn], do: {:ok, "RTN"}
  defp frame_label(:tnw, _, _, _), do: {:ok, "TNW"}
  defp frame_label(_, _, _, _), do: {:error, :unsupported_maneuver_frame}

  defp mass_change(%{isp_s: nil}, opts) do
    case opts[:delta_mass_kg] do
      d when is_number(d) and d < 0 -> {:ok, d}
      _ -> {:error, :maneuver_mass_change_required}
    end
  end

  defp mass_change(b, opts) do
    case opts[:pre_burn_mass_kg] do
      m when is_number(m) and m > 0 ->
        {:ok,
         m *
           (:math.exp(
              -1000 * Orbital.Foundation.Vector3.norm(b.delta_v_km_s) / (9.80665 * b.isp_s)
            ) - 1)}

      _ ->
        {:error, :invalid_maneuver_mass}
    end
  end
end
