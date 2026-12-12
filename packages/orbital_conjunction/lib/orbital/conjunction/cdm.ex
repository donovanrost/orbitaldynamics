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
  def assess(%Cdm{} = msg, opts \\ []), do: assess(msg, opts, %{})

  @doc false
  def assess(%Cdm{objects: {a, b}} = msg, opts, assumed) do
    opts =
      case Keyword.fetch(opts, :offset_variation) do
        {:ok, true} ->
          Keyword.put(opts, :offset_variation, centre: :declared_tca)

        {:ok, settings} when is_list(settings) ->
          Keyword.put(opts, :offset_variation, Keyword.put_new(settings, :centre, :declared_tca))

        _ ->
          opts
      end

    with {:ok, r, source} <- radius(a, b, opts),
         {:ok, epoch} <- Cdm.tca(msg),
         {:ok, p} <- state(a, epoch, opts),
         {:ok, s} <- state(b, epoch, opts),
         cp = Map.get(assumed, 0, cov(a, opts)),
         cs = Map.get(assumed, 1, cov(b, opts)),
         {:ok, result} <- Conjunction.assess(p, cp, s, cs, r, opts) do
      result = %{result | radius_source: source}

      if map_size(assumed) == 0 do
        {:ok, result}
      else
        bound =
          case Map.keys(assumed) do
            [0] -> known_bound(p, s, cs, s, r)
            [1] -> known_bound(p, s, cp, p, r)
            _ -> %{status: :unavailable, reason: :no_supplied_covariance}
          end

        {:ok,
         result
         |> Map.from_struct()
         |> Map.put(:known_covariance_bound, bound)
         |> Map.put(:offset_variation, %{status: :skipped, reason: :assumed_position_covariance})}
      end
    end
  end

  defp known_bound(p, s, cov, state, r) do
    alias Orbital.Conjunction.{Covariance, Encounter}
    alias Orbital.Foundation.Vector3

    with {:ok, c, _} <- Covariance.inertial(cov, state),
         {:ok, %{sigma_km: {sx, sz}}} <-
           Encounter.project(
             Vector3.subtract(p.position_km, s.position_km),
             Vector3.subtract(p.velocity_km_s, s.velocity_km_s),
             c,
             r,
             :reject
           ) do
      ratio = sx / sz
      # Projected eigenvalue roundoff scales with the spectral condition number.
      bound = r / sx * (r / sz) / 2

      if ratio < 1.0e5 and (bound > 0 or r == 0) do
        %{status: :available, probability: min(1.0, bound * (1 + 1.0e-13 * ratio * ratio))}
      else
        %{status: :unavailable, reason: :numerical_range}
      end
    else
      {:error, reason} -> %{status: :unavailable, reason: reason}
    end
  rescue
    ArithmeticError -> %{status: :unavailable, reason: :numerical_range}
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

  defp cov(%{covariance: %{frame: "RTN", values: v}}, opts) do
    if opts[:offset_variation] && tuple_size(v) >= 21 do
      {:rtn, for(i <- 0..5, do: for(j <- 0..5, do: entry(v, max(i, j), min(i, j))))}
    else
      position(v)
    end
  end

  defp cov(_, _), do: nil

  defp entry(v, i, j), do: elem(v, div(i * (i + 1), 2) + j) / 1.0e6

  defp position(v) do
    [a, b, c, d, e, f] = for i <- 0..5, do: elem(v, i) / 1.0e6
    {:rtn, {{a, b, d}, {b, c, e}, {d, e, f}}}
  end
end
