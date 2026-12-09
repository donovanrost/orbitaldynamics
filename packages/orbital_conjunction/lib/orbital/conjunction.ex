defmodule Orbital.Conjunction do
  @moduledoc """
  Circular two-dimensional collision probability for a short rectilinear encounter.
  The errors are independent Gaussian positions with constant covariance during the encounter.
  The Foster–Estes disc integral uses Alfano's one-dimensional reduction and Elrod quadrature.

  We project the miss vector to the plane normal to relative velocity, equivalent to
  a linear TCA adjustment. A velocity-only basis supports coincident positions.
  Difficult geometries use segmented normal-probability integration without CARA's
  five-sigma truncation. The probability does not assess curvature or covariance evolution.
  """
  alias Orbital.Astro.EarthOrientation.Matrix
  alias Orbital.Conjunction.{Covariance, Disc}
  alias Orbital.Foundation.{Epoch, Frame, StateVector}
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
    method: :foster_alfano_circle,
    curvilinear_assessment: :not_performed
  ]

  @frames [Frame.gcrf(), Frame.earth_inertial_j2000(), Frame.teme(), Frame.tod(), Frame.mod()]

  @doc """
  Assess two Earth-centered states at one physical epoch. Each covariance is
  tagged `{:inertial, rows}` or `{:rtn, rows}`; the top-left symmetric 3×3
  block is in km². The combined radius is in km. Set `npd: :reject` to
  reject projected covariance needing CARA's radius-dependent floor.
  """
  def assess(primary, primary_cov, secondary, secondary_cov, radius_km, opts \\ [])

  def assess(%StateVector{} = p, cp, %StateVector{} = s, cs, r, opts) do
    policy = Keyword.get(opts, :npd, :remediate)

    cond do
      not is_number(r) or r < 0 ->
        {:error, :invalid_radius}

      policy not in [:remediate, :reject] ->
        {:error, :invalid_npd_policy}

      p.frame.center != :earth or s.frame.center != :earth ->
        {:error, :unsupported_center}

      p.frame != s.frame ->
        {:error, :frame_mismatch}

      p.frame not in @frames ->
        {:error, :unsupported_reference_frame}

      not same_epoch?(p.epoch, s.epoch) ->
        {:error, :epoch_mismatch}

      true ->
        with {:ok, a, an} <- Covariance.inertial(cp, p),
             {:ok, b, bn} <- Covariance.inertial(cs, s) do
          combined = Covariance.add(a, b)

          encounter(
            V.subtract(p.position_km, s.position_km),
            V.subtract(p.velocity_km_s, s.velocity_km_s),
            combined,
            r,
            policy,
            %{primary: an, secondary: bn, combined: not Covariance.positive?(combined)}
          )
        end
    end
  rescue
    ArithmeticError -> {:error, :numerical_range}
  end

  def assess(_, _, _, _, _, _), do: {:error, :invalid_state}

  defp same_epoch?(%Epoch{} = a, %Epoch{} = b) when a == b, do: true

  defp same_epoch?(a, b) do
    with {:ok, t} <- Epoch.convert(a, :tai), {:ok, u} <- Epoch.convert(b, :tai) do
      t == u
    else
      _ -> false
    end
  end

  defp encounter(dr, dv, c, r, policy, npd) do
    speed = V.norm(dv)

    if speed == 0 do
      {:error, :zero_relative_speed}
    else
      normal = V.scale(dv, 1 / speed)
      seed = if abs(elem(normal, 0)) < 0.8, do: {1, 0, 0}, else: {0, 1, 0}
      axis = V.cross(normal, seed)
      u = V.scale(axis, 1 / V.norm(axis))
      w = V.cross(normal, u)
      cu = Matrix.rotate(c, u)
      cw = Matrix.rotate(c, w)
      a = V.dot(u, cu)
      b = (V.dot(w, cu) + V.dot(u, cw)) / 2
      d = V.dot(w, cw)
      # Jacobi's stable tangent avoids subtracting nearly equal trace and gap.
      delta = (a - d) / 2
      gap = :math.sqrt(delta * delta + b * b)

      t =
        cond do
          b == 0 -> 0.0
          delta >= 0 -> b / (delta + gap)
          true -> b / (delta - gap)
        end

      cos = 1 / :math.sqrt(1 + t * t)
      x = V.dot(dr, u)
      z = V.dot(dr, w)
      first = {a + t * b, abs(cos * (x + t * z))}
      second = {d - t * b, abs(cos * (z - t * x))}
      {{large, xm}, {small, zm}} = if first >= second, do: {first, second}, else: {second, first}
      floor = (1.0e-4 * r) ** 2

      cond do
        large <= 0 ->
          {:error, :nonpositive_projected_covariance}

        small <= 0 and floor == 0 ->
          {:error, :singular_projected_covariance}

        small < floor and policy == :reject ->
          {:error, :projected_covariance_requires_remediation}

        true ->
          sx = :math.sqrt(max(large, floor))
          sz = :math.sqrt(max(small, floor))

          {:ok,
           %__MODULE__{
             probability: Disc.probability(xm, zm, sx, sz, r),
             coppola_bounds_s:
               bounds(
                 {normal, cu, cw, c},
                 {a, b, d, large * small},
                 {x, z},
                 speed,
                 r,
                 npd.combined
               ),
             radius_km: r,
             radius_source: :caller,
             relative_speed_km_s: speed,
             linear_tca_offset_s: -V.dot(dr, normal) / speed,
             sigma_km: {sx, sz},
             miss_km: {xm, zm},
             npd: npd,
             raw_eigenvalues_km2: {large, small},
             floor_km2: floor,
             remediated?: small < floor
           }}
      end
    end
  end

  # Coppola linear encounter interval relative to rectilinear TCA, gamma=1e-16.
  # A remediated encounter plane cannot restore a valid 3D covariance.
  defp bounds(_, _, _, _, _, true), do: :unavailable

  defp bounds({n, cu, cw, c}, {a, b, d, det}, {x, z}, speed, r, false) when det > 0 do
    nu = V.dot(n, cu)
    nw = V.dot(n, cw)
    bu = (d * nu - b * nw) / det
    bw = (a * nw - b * nu) / det
    beta2 = bu * bu + bw * bw
    offset = bu * x + bw * z
    variance = V.dot(n, Matrix.rotate(c, n)) - bu * nu - bw * nw
    spread = 8.304785425194114 * :math.sqrt(max(0.0, variance))

    {(offset - r * :math.sqrt(1 + beta2) - spread) / speed,
     (offset + r * :math.sqrt(beta2) + spread) / speed}
  end

  defp bounds(_, _, _, _, _, false), do: :unavailable
end
