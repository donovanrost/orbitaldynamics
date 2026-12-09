defmodule Orbital.Conjunction.Cdm do
  @moduledoc """
  Assess a decoded CDM using its RTN position covariances. For Earth-fixed states,
  construct RTN from the transformed inertial position and velocity, following NASA CARA.
  """
  alias Orbital.Astro.FrameTransform
  alias Orbital.Ccsds.Cdm
  alias Orbital.Conjunction
  alias Orbital.Foundation.{CentralBody, Frame, StateVector}

  @doc "Pass combined `:radius_km` or both wire HBR values. ITRF needs an explicit `:frame_provider`."
  def assess(%Cdm{objects: {a, b}} = msg, opts \\ []) do
    with {:ok, r, source} <- radius(a, b, opts),
         {:ok, epoch} <- Cdm.tca(msg),
         {:ok, p} <- state(a, epoch, opts),
         {:ok, s} <- state(b, epoch, opts),
         {:ok, result} <- Conjunction.assess(p, cov(a), s, cov(b), r, opts) do
      {:ok, %{result | radius_source: source}}
    end
  end

  defp radius(a, b, opts) do
    case Keyword.fetch(opts, :radius_km) do
      {:ok, r} ->
        {:ok, r, :caller}

      :error ->
        case {a.additional["HBR"], b.additional["HBR"]} do
          {r, s} when is_number(r) and r >= 0 and is_number(s) and s >= 0 ->
            {:ok, (r + s) / 1000, :object_radii}

          _ ->
            {:error, :missing_or_invalid_object_radius}
        end
    end
  end

  defp state(obj, epoch, opts) do
    {x, y, z, vx, vy, vz} = obj.state

    with {:ok, frame} <- Cdm.frame(obj) do
      state = StateVector.new!({x, y, z}, {vx, vy, vz}, epoch, frame)

      if frame == Frame.itrf() do
        case Keyword.fetch(opts, :frame_provider) do
          {:ok, provider} ->
            with {:ok, %{state: inertial}} <-
                   FrameTransform.transform(
                     state,
                     Frame.earth_inertial_j2000(),
                     CentralBody.earth(),
                     provider
                   ),
                 do: {:ok, inertial}

          :error ->
            {:error, :earth_orientation_required}
        end
      else
        {:ok, state}
      end
    end
  end

  defp cov(%{covariance: %{frame: "RTN", values: v}}) do
    [a, b, c, d, e, f] = for i <- 0..5, do: elem(v, i) / 1.0e6
    {:rtn, {{a, b, d}, {b, c, e}, {d, e, f}}}
  end
end
