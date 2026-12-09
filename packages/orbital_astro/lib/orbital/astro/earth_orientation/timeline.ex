defmodule Orbital.Astro.EarthOrientation.Timeline do
  @moduledoc """
  Earth-orientation source paired with a CIP table for a closed query span.
  Times outside the prepared span are rejected. Nominal orientation uses zero
  DUT1, polar motion, celestial pole offsets and excess length of day.
  """
  alias Orbital.Astro.EarthOrientation
  alias EarthOrientation.{Parameters, Series, CIPTable}
  alias Orbital.Foundation.{Epoch, Frame}
  @enforce_keys [:source, :cip, :predicted]
  defstruct @enforce_keys

  {:ok, zero} =
    Parameters.new(%{
      ut1_utc_s: 0.0,
      xp_arcsec: 0.0,
      yp_arcsec: 0.0,
      dx_mas: 0.0,
      dy_mas: 0.0,
      lod_s: 0.0
    })

  @zero zero

  def nominal, do: %__MODULE__{source: :nominal, cip: :exact, predicted: :allow}

  def prepare(source, first, last, opts \\ []) do
    predicted = Keyword.get(opts, :predicted, :allow)

    with true <- predicted in [:allow, :reject],
         :ok <- freshness(source, opts),
         {:ok, a} <- tt(source, first),
         {:ok, b} <- tt(source, last),
         {:ok, cip} <- CIPTable.build(a.seconds_since_j2000, b.seconds_since_j2000) do
      {:ok, %__MODULE__{source: source, cip: cip, predicted: predicted}}
    else
      false -> {:error, :invalid_prediction_policy}
      error -> error
    end
  end

  defp freshness(source, opts) do
    case Keyword.fetch(opts, :max_age_days) do
      :error -> :ok
      {:ok, limit} -> Series.check_age(source, Keyword.get(opts, :as_of), limit)
    end
  end

  defp tt(%Series{} = s, epoch) do
    with {:ok, tai} <- Series.to_tai(s, epoch), do: Epoch.convert(tai, :tt)
  end

  defp tt(:nominal, epoch), do: tt(@zero, epoch)
  defp tt(%Parameters{} = p, epoch), do: Epoch.convert(epoch, :tt, ut1_utc: p.supplied.ut1_utc_s)
  defp tt(_, _), do: {:error, :invalid_orientation_source}

  def parameters(%__MODULE__{source: :nominal}, _), do: {:ok, @zero, %{quality: :nominal}}
  def parameters(%__MODULE__{source: %Parameters{} = p}, _), do: {:ok, p, %{quality: :fixed}}

  def parameters(%__MODULE__{source: %Series{} = s, predicted: policy}, epoch),
    do: Series.sample(s, epoch, policy)

  def rotation_at(%__MODULE__{} = timeline, epoch, frame) do
    with {:ok, p, _} <- parameters(timeline, epoch),
         {:ok, r} <- EarthOrientation.rotation(epoch, p, timeline.cip) do
      cond do
        frame == Frame.earth_inertial_j2000() -> {:ok, EarthOrientation.from_eme2000(r)}
        frame == Frame.gcrf() -> {:ok, r}
        true -> {:error, :unsupported_celestial_frame}
      end
    end
  end
end
