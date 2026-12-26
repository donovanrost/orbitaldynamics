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
  def assess(%Cdm{} = msg, opts, assumed) do
    case assess_many(msg, opts, assumed, [], nil) do
      {:ok, result, []} -> result
      error -> error
    end
  end

  @doc false
  def assess_many(msg, opts, assumed, radii, states) do
    opts =
      case Keyword.fetch(opts, :offset_variation) do
        value when value in [:error, {:ok, false}, {:ok, nil}] ->
          if Keyword.keyword?(opts[:pc3d]) and opts[:pc3d][:mode] == :triggered,
            do: Keyword.put(opts, :offset_variation, centre: :declared_tca),
            else: opts

        {:ok, true} ->
          Keyword.put(opts, :offset_variation, centre: :declared_tca)

        {:ok, settings} when is_list(settings) ->
          Keyword.put(opts, :offset_variation, Keyword.put_new(settings, :centre, :declared_tca))

        _ ->
          opts
      end

    with {:ok, {p, a_cov, s, b_cov, r, source}} <- inputs(msg, opts, states),
         cp = Map.get(assumed, 0, a_cov),
         cs = Map.get(assumed, 1, b_cov),
         {:ok, selected, alternatives} <-
           Conjunction.assess_many(p, cp, s, cs, r, assumption_options(assumed, opts), radii) do
      selected =
        with {:ok, result} <- selected,
             do: {:ok, %{result | radius_source: source, source_deviations: msg.deviations}}

      {:ok, selected, alternatives}
    end
  end

  @doc "Resolve aligned states, tagged covariances, combined radius and source. Request offset variation for full matrices."
  def inputs(msg, opts), do: inputs(msg, opts, nil)

  @doc false
  def states(%Cdm{objects: {a, b}} = msg, opts) do
    case Cdm.tca(msg) do
      {:ok, epoch} -> {state(a, epoch, opts), state(b, epoch, opts)}
      error -> {error, error}
    end
  end

  defp inputs(%Cdm{objects: {a, b}} = msg, opts, resolved) do
    with {:ok, r, source} <- radius(a, b, opts),
         {first, second} <- resolved || states(msg, opts),
         {:ok, p} <- first,
         {:ok, s} <- second do
      {:ok, {p, cov(a, opts), s, cov(b, opts), r, source}}
    end
  end

  defp assumption_options(blocks, opts) when map_size(blocks) == 0, do: opts

  defp assumption_options(blocks, opts) do
    object =
      case Map.keys(blocks) do
        [0] -> :primary
        [1] -> :secondary
        _ -> :both
      end

    Keyword.put(opts, :assumed, object)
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
    if (opts[:offset_variation] || opts[:pc3d]) && tuple_size(v) >= 21 do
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
