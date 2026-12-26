defmodule Orbital.Conjunction.Encounter do
  @moduledoc false
  alias Orbital.Conjunction.Disc
  alias Orbital.Astro.EarthOrientation.Matrix
  alias Orbital.Foundation.Vector3, as: V

  alias Orbital.Foundation.{Epoch, Frame, StateVector}

  @frames [
    Frame.gcrf(),
    Frame.earth_inertial_j2000(),
    Frame.teme(),
    Frame.tod(),
    Frame.mod_fk5(),
    Frame.tod_fk5(),
    Frame.mod()
  ]

  @doc false
  def validate_pair(%StateVector{} = p, %StateVector{} = s, r) do
    cond do
      not is_number(r) or r < 0 ->
        {:error, :invalid_radius}

      p.frame.center != :earth or s.frame.center != :earth ->
        {:error, :unsupported_center}

      p.frame != s.frame ->
        {:error, :frame_mismatch}

      p.frame not in @frames ->
        {:error, :unsupported_reference_frame}

      not same_epoch?(p.epoch, s.epoch) ->
        {:error, :epoch_mismatch}

      true ->
        :ok
    end
  end

  def validate_pair(_, _, _), do: {:error, :invalid_state}

  def project(dr, dv, c, r, policy) do
    with {:ok, setup} <- prepare(dr, dv, c), do: at_radius(setup, r, policy)
  end

  def prepare(dr, dv, c) do
    speed = V.norm(dv)

    if speed == 0 do
      {:error, :zero_relative_speed}
    else
      normal = V.scale(dv, 1 / speed)
      seed = if abs(elem(normal, 0)) < 0.8, do: {1, 0, 0}, else: {0, 1, 0}
      axis = V.cross(normal, seed)
      u = V.scale(axis, 1 / V.norm(axis))
      w = V.cross(normal, u)
      project_on_plane(dr, normal, speed, u, w, c)
    end
  end

  def known_covariance_bound(
        %{plane: {{normal, _, _, _, u, w}, _, _}, radius_km: r, relative_speed_km_s: speed},
        c
      ) do
    with {:ok, setup} <- project_on_plane({0, 0, 0}, normal, speed, u, w, c),
         {:ok, %{sigma_km: {sx, sz}}} <- at_radius(setup, r, :reject) do
      ratio = sx / sz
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

  defp project_on_plane(dr, normal, speed, u, w, c) do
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
    plane = {{normal, cu, cw, c, u, w}, {a, b, d, large * small}, {x, z}}
    {:ok, {large, small, xm, zm, speed, -V.dot(dr, normal) / speed, plane}}
  end

  def at_radius({large, small, xm, zm, speed, offset, plane}, r, policy) do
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
         %{
           miss_km: {xm, zm},
           sigma_km: {sx, sz},
           raw_eigenvalues_km2: {large, small},
           floor_km2: floor,
           remediated?: small < floor,
           radius_km: r,
           relative_speed_km_s: speed,
           linear_tca_offset_s: offset,
           plane: plane
         }}
    end
  end

  def probability(%{miss_km: {x, z}, sigma_km: {sx, sz}, radius_km: r}),
    do: Disc.probability(x, z, sx, sz, r)

  def duration(%{plane: {axes, projected, miss}, relative_speed_km_s: speed, radius_km: r}, npd),
    do: bounds(axes, projected, miss, speed, r, npd)

  # Coppola linear encounter interval relative to rectilinear TCA, gamma=1e-16.
  # A remediated encounter plane cannot restore a valid 3D covariance.
  defp bounds(_, _, _, _, _, true), do: :unavailable

  defp bounds({n, cu, cw, c, u, w}, {a, b, d, det}, {x, z}, speed, r, false) when det > 0 do
    nu = V.dot(n, cu)
    nw = V.dot(n, cw)
    bu = (d * nu - b * nw) / det
    bw = (a * nw - b * nu) / det

    {bu, bw} =
      if det < 1.0e-5 * (a + d) * (a + d) do
        # Orthogonalize in the covariance inner product. Forming the determinant
        # of the 2x2 normal equations loses accuracy for elongated ellipses.
        if a >= d do
          wp = V.subtract(w, V.scale(u, b / a))
          coef = V.dot(wp, Matrix.rotate(c, n)) / V.dot(wp, Matrix.rotate(c, wp))
          {(nu - b * coef) / a, coef}
        else
          up = V.subtract(u, V.scale(w, b / d))
          coef = V.dot(up, Matrix.rotate(c, n)) / V.dot(up, Matrix.rotate(c, up))
          {coef, (nw - b * coef) / d}
        end
      else
        {bu, bw}
      end

    beta2 = bu * bu + bw * bw
    offset = bu * x + bw * z
    residual = V.subtract(V.subtract(n, V.scale(u, bu)), V.scale(w, bw))
    variance = V.dot(residual, Matrix.rotate(c, residual))
    spread = 8.304785425194114 * :math.sqrt(max(0.0, variance))

    {(offset - r * :math.sqrt(1 + beta2) - spread) / speed,
     (offset + r * :math.sqrt(beta2) + spread) / speed}
  end

  defp bounds(_, _, _, _, _, false), do: :unavailable
  defp same_epoch?(%Epoch{} = a, %Epoch{} = b) when a == b, do: true

  defp same_epoch?(a, b) do
    with {:ok, t} <- Epoch.convert(a, :tai), {:ok, u} <- Epoch.convert(b, :tai) do
      t == u
    else
      _ -> false
    end
  end
end
