defmodule Orbital.Conjunction do
  @moduledoc """
  Circular two-dimensional collision probability for a short rectilinear encounter.
  The errors are independent Gaussian positions with constant covariance during the encounter.
  The Foster–Estes disc integral uses Alfano's one-dimensional reduction and Elrod quadrature.

  We project the miss vector to the plane normal to relative velocity, equivalent to
  a linear TCA adjustment. A velocity-only basis supports coincident positions.
  Difficult geometries use segmented normal-probability integration without CARA's
  five-sigma truncation. Use `offset_variation: true` with full state covariances for Hall’s two-body validity diagnostic.
  """
  alias Orbital.Conjunction.{Covariance, Encounter}
  alias Orbital.Foundation.StateVector
  alias Orbital.Foundation.Vector3, as: V

  defstruct [
    :probability,
    :relative_speed_km_s,
    :linear_tca_offset_s,
    :coppola_bounds_s,
    :sigma_km,
    :miss_km,
    :npd,
    :raw_eigenvalues_km2,
    :floor_km2,
    :remediated?,
    :radius_km,
    :radius_source,
    :known_covariance_bound,
    source_deviations: [],
    method: :foster_alfano_circle,
    max_probability: nil,
    pc3d: nil,
    offset_variation: nil
  ]

  @doc """
  Assess two Earth-centered states at one physical epoch. Each covariance is
  tagged `{:inertial, rows}` or `{:rtn, rows}`; the top-left symmetric 3×3
  block is in km². The combined radius is in km. Set `npd: :reject` to
  reject projected covariance needing CARA's radius-dependent floor.

  At TCA, pass `pc3d: true` for Hall's expected collision count or
  `pc3d: [mode: :triggered]` to check curvilinear usage indicators
  and offset variation first. Supply full positive definite state covariances.
  Optional `:window_s` bounds straddle zero and `:max_evaluations` caps the time samples.

  Pass `max_probability: true` for the common-scale maximum, optionally
  `[scale_bounds: {lo, hi}, tolerance: 0.001]`.
  `:max_decision_threshold` and `:variation_pc_floor` take probabilities in [0,1].
  They gate requested diagnostics by a common-scale upper bound and nominal Pc respectively.
  Set `:assumed` to `:primary`, `:secondary` or `:both` for assumed RTN position covariance.
  This always evaluates common-scale sensitivity and the known-object bound when available.
  A requested variation is marked skipped for position-only assumptions.
  With full 6×6 state covariances, `offset_variation: true` evaluates the Hall statistic. Its options include
  `:boundary` (default 0.8) and `:max_evaluations` (default 513).
  """
  def assess(primary, primary_cov, secondary, secondary_cov, radius_km, opts \\ [])

  def assess(p, cp, s, cs, r, opts) do
    case assess_many(p, cp, s, cs, r, opts, []) do
      {:ok, result, []} -> result
      error -> error
    end
  end

  @doc false
  def assess_many(%StateVector{} = p, cp, %StateVector{} = s, cs, r, opts, radii) do
    policy = Keyword.get(opts, :npd, :remediate)
    validation_radius = if r == :missing_radius and radii != [], do: hd(radii), else: r

    cond do
      policy not in [:remediate, :reject] ->
        {:error, :invalid_npd_policy}

      not valid_diagnostics?(opts) ->
        {:error, :invalid_diagnostic_options}

      (error = Encounter.validate_pair(p, s, validation_radius)) != :ok ->
        error

      true ->
        with {:ok, a, an} <- Covariance.inertial(cp, p),
             {:ok, b, bn} <- Covariance.inertial(cs, s) do
          combined = Covariance.add(a, b)

          with {:ok, setup} <-
                 Encounter.prepare(
                   V.subtract(p.position_km, s.position_km),
                   V.subtract(p.velocity_km_s, s.velocity_km_s),
                   combined
                 ) do
            npd = %{primary: an, secondary: bn, combined: not Covariance.positive?(combined)}

            {selected, prepared} =
              case at_radius(setup, r, policy, npd, a, b, opts[:assumed]) do
                {:ok, nominal} ->
                  {result, prepared} = diagnostics(nominal, p, cp, s, cs, opts)
                  {{:ok, result}, prepared}

                error ->
                  {error, nil}
              end

            alternatives =
              Enum.map(radii, fn radius ->
                with {:ok, alt} <- at_radius(setup, radius, policy, npd, a, b, nil) do
                  extra =
                    if prepared && opts[:sweep_pc3d],
                      do: Orbital.Conjunction.Pc3D.alternative(prepared, alt)

                  {:ok, %{alt | pc3d: extra}}
                end
              end)

            {:ok, selected, alternatives}
          end
        end
    end
  rescue
    ArithmeticError -> {:error, :numerical_range}
  end

  def assess_many(_, _, _, _, _, _, _), do: {:error, :invalid_state}

  defp at_radius(_, :missing_radius, _, _, _, _, _), do: {:error, :missing_radius}

  defp at_radius(setup, r, policy, npd, a, b, assumed) do
    with {:ok, projected} <- Encounter.at_radius(setup, r, policy) do
      nominal = %__MODULE__{
        miss_km: projected.miss_km,
        sigma_km: projected.sigma_km,
        floor_km2: projected.floor_km2,
        remediated?: projected.remediated?,
        raw_eigenvalues_km2: projected.raw_eigenvalues_km2,
        radius_km: r,
        relative_speed_km_s: projected.relative_speed_km_s,
        linear_tca_offset_s: projected.linear_tca_offset_s,
        probability: Encounter.probability(projected),
        radius_source: :caller,
        coppola_bounds_s: Encounter.duration(projected, npd.combined),
        npd: npd
      }

      bound =
        case assumed do
          :primary -> Encounter.known_covariance_bound(projected, b)
          :secondary -> Encounter.known_covariance_bound(projected, a)
          :both -> %{status: :unavailable, reason: :no_supplied_covariance}
          nil -> nil
        end

      {:ok, %{nominal | known_covariance_bound: bound}}
    end
  rescue
    ArithmeticError -> {:error, :numerical_range}
  end

  defp diagnostics(nominal, _, _, _, _, []), do: {nominal, nil}

  defp diagnostics(nominal, p, cp, s, cs, opts) do
    maximum =
      case opts[:max_probability] || (opts[:assumed] && true) do
        value when value in [false, nil] ->
          nil

        value ->
          threshold = if is_nil(opts[:assumed]), do: opts[:max_decision_threshold]

          upper =
            if is_number(threshold), do: Orbital.Conjunction.MaxProbability.upper_bound(nominal)

          if is_number(upper) and upper < threshold do
            %{status: :skipped, reason: :cannot_reach_elevated, upper_bound: upper}
          else
            Orbital.Conjunction.MaxProbability.evaluate(nominal, options(value))
          end
      end

    floor = Keyword.get(opts, :variation_pc_floor, 0)

    assumed = opts[:assumed]

    variation =
      case opts[:offset_variation] || (is_list(opts[:pc3d]) and opts[:pc3d][:mode] == :triggered) do
        value when value in [false, nil] ->
          nil

        _ when not is_nil(assumed) ->
          %{status: :skipped, reason: :assumed_position_covariance}

        _ when nominal.probability < floor ->
          %{status: :skipped, reason: :below_pc_floor, floor: floor}

        value ->
          Orbital.Conjunction.OffsetVariation.evaluate(
            nominal,
            p,
            cp,
            s,
            cs,
            options(value)
          )
      end

    {extra, prepared} =
      if opts[:pc3d] do
        Orbital.Conjunction.Pc3D.assess_prepared(
          p,
          cp,
          s,
          cs,
          nominal.radius_km,
          nominal,
          variation,
          options(opts[:pc3d])
        )
      else
        {nil, nil}
      end

    {%{nominal | max_probability: maximum, offset_variation: variation, pc3d: extra}, prepared}
  end

  defp valid_diagnostics?([]), do: true

  defp valid_diagnostics?(opts) do
    floor = Keyword.get(opts, :variation_pc_floor, 0)
    threshold = opts[:max_decision_threshold]

    Orbital.Conjunction.Pc3D.valid?(opts[:pc3d]) and probability?(floor) and
      (is_nil(threshold) or probability?(threshold)) and
      opts[:assumed] in [nil, :primary, :secondary, :both] and
      Enum.all?([:max_probability, :offset_variation], fn key ->
        value = opts[key]
        value in [nil, true, false] or Keyword.keyword?(value)
      end)
  end

  defp probability?(x), do: is_number(x) and x >= 0 and x <= 1

  defp options(true), do: []
  defp options(opts), do: opts
end
