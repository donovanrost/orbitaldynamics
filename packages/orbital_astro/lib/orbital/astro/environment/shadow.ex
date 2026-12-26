defmodule Orbital.Astro.Environment.Shadow do
  @moduledoc "Geometric occultation by spherical bodies with uniform apparent discs."
  alias Orbital.Foundation.Arguments
  alias Orbital.Foundation.Vector3, as: V

  @doc "Axial coordinate, distance from the shadow axis, and signed sunlight margin (km) for parallel rays."
  def point_sun_cylinder(position, sun_unit, radius) do
    axial = V.dot(position, sun_unit)
    distance = V.norm(V.subtract(position, V.scale(sun_unit, axial)))
    {axial, distance, max(axial, distance - radius)}
  end

  @doc "The same finite-source geometry for three simultaneous states in one explicit frame."
  def geometry_states(observer, s, luminary_radius_km, b, occulter_radius_km) do
    Arguments.positive!(luminary_radius_km, "luminary radius")
    Arguments.positive!(occulter_radius_km, "occulter radius")

    unless Enum.all?(
             [s, b],
             &(Orbital.Foundation.Frame.compatible?(&1.frame, observer.frame) and
                 &1.epoch == observer.epoch)
           ),
           do: raise(ArgumentError, "occultation states must share frame and epoch")

    l = V.subtract(s.position_km, observer.position_km)
    c = V.subtract(b.position_km, observer.position_km)
    dl = V.norm(l)
    dc = V.norm(c)

    cond do
      dl <= luminary_radius_km or dc <= occulter_radius_km ->
        {:error, :observer_inside_occultation_body}

      V.norm(V.subtract(s.position_km, b.position_km)) <=
          luminary_radius_km + occulter_radius_km ->
        {:error, :overlapping_occultation_bodies}

      dc - occulter_radius_km > dl + luminary_radius_km ->
        {:ok,
         %{
           outer: 1.0,
           outer_rate: 0.0,
           umbra: 1.0,
           umbra_rate: 0.0,
           antumbra: 1.0,
           antumbra_rate: 0.0,
           metadata: %{
             "regime" => "none",
             "visible_fraction" => 1.0,
             "depth_order" => "occulter_behind_source"
           }
         }}

      dc + occulter_radius_km >= dl - luminary_radius_km ->
        {:unknown, :occultation_depth_order_unresolved}

      true ->
        lv = V.subtract(s.velocity_km_s, observer.velocity_km_s)
        cv = V.subtract(b.velocity_km_s, observer.velocity_km_s)
        lu = V.scale(l, 1 / dl)
        cu = V.scale(c, 1 / dc)
        lrate = V.dot(lu, lv)
        crate = V.dot(cu, cv)
        alpha = :math.asin(luminary_radius_km / dl)
        beta = :math.asin(occulter_radius_km / dc)

        arate =
          -luminary_radius_km * lrate /
            (dl * dl * :math.sqrt(1 - :math.pow(luminary_radius_km / dl, 2)))

        brate =
          -occulter_radius_km * crate /
            (dc * dc * :math.sqrt(1 - :math.pow(occulter_radius_km / dc, 2)))

        dot = max(-1.0, min(1.0, V.dot(lu, cu)))

        dotrate =
          V.dot(V.scale(V.subtract(lv, V.scale(lu, lrate)), 1 / dl), cu) +
            V.dot(lu, V.scale(V.subtract(cv, V.scale(cu, crate)), 1 / dc))

        separation = :math.atan2(V.norm(V.cross(lu, cu)), dot)
        {outer, contact} = cosine_margins(luminary_radius_km / dl, occulter_radius_km / dc, dot)
        # Continuous conjunction margins, including the equal-angular-size
        # transition. An inactive branch must not jump to an arbitrary constant.
        contact_rate = -:math.sin(beta - alpha) * (brate - arate) - dotrate
        umbra = max(alpha - beta, contact)
        antumbra = max(beta - alpha, contact)
        umbra_rate = branch_rate(alpha - beta, arate - brate, contact, contact_rate)
        antumbra_rate = branch_rate(beta - alpha, brate - arate, contact, contact_rate)

        regime =
          cond do
            separation >= alpha + beta -> "none"
            beta >= alpha and separation <= beta - alpha -> "umbra"
            alpha > beta and separation <= alpha - beta -> "antumbra"
            true -> "penumbra"
          end

        {:ok,
         %{
           outer: outer,
           outer_rate: -:math.sin(alpha + beta) * (arate + brate) - dotrate,
           umbra: umbra,
           umbra_rate: umbra_rate,
           antumbra: antumbra,
           antumbra_rate: antumbra_rate,
           metadata: %{
             "regime" => regime,
             "visible_fraction" => visible_fraction(alpha, beta, separation),
             "source_angular_radius_rad" => alpha,
             "occulter_angular_radius_rad" => beta,
             "angular_separation_rad" => separation
           }
         }}
    end
  end

  defp branch_rate(a, da, b, db) do
    cond do
      a > b -> da
      b > a -> db
      true -> nil
    end
  end

  @doc "Uniform apparent angular-circle overlap, including annular containment; not a radiance integral."
  def visible_fraction(a, b, d) do
    Arguments.positive!(a, "apparent source radius")
    Arguments.positive!(b, "apparent occulting radius")
    Arguments.number!(d, "apparent separation", 0, :math.pi())

    fraction(a, b, d)
  end

  defp fraction(a, b, d) when d >= a + b, do: 1.0
  defp fraction(a, b, d) when d <= b - a, do: 0.0
  defp fraction(a, b, d) when d <= a - b, do: 1 - b * b / (a * a)
  defp fraction(a, b, d), do: elem(lens(a, b, d), 0)

  # Chord half-height from Heron's factored product. atan2 remains well
  # conditioned for small segments at grazing incidence.
  defp lens(a, b, d) do
    h = :math.sqrt(max(0.0, (a + b - d) * (d + a - b) * (d - a + b) * (d + a + b))) / (2 * d)
    x = ((d - b) * (d + b) + a * a) / (2 * d)
    y = ((d - a) * (d + a) + b * b) / (2 * d)
    u = :math.atan2(h, x)
    v = :math.atan2(h, y)
    masked = (segment(u) + b / a * (b / a) * segment(v)) / :math.pi()
    {max(0.0, min(1.0, 1 - masked)), u, v, h}
  end

  defp segment(t) when t < 0.01, do: t * t * t * (2 / 3 - t * t * (2 / 15 - t * t * 4 / 315))
  defp segment(t), do: t - :math.sin(t) * :math.cos(t)

  @zero {0.0, 0.0, 0.0}
  @sun_radius 695_700.0
  @moon_radius 1737.4
  def sun_radius_km, do: @sun_radius
  def moon_radius_km, do: @moon_radius

  defp cosine_margins(sa, sb, dot) do
    cos_product = :math.sqrt((1 - sa * sa) * (1 - sb * sb))
    {cos_product - sa * sb - dot, cos_product + sa * sb - dot}
  end

  @doc "Signed contact margins for any obscuration, full umbra and annular containment (negative inside)."
  def contact_margins(r, sun, body), do: contacts(r, sun, body, nil)

  @doc "Contact value and observer position gradient (1/km) for outer, umbra or antumbra (indices 0..2)."
  def contact_gradient(r, sun, body, index) when index in 0..2, do: contacts(r, sun, body, index)

  defp contacts(r, sun, {body, radius}, index) do
    source = V.subtract(sun, r)
    occ = V.subtract(body, r)
    ds = V.norm(source)
    db = V.norm(occ)

    cond do
      ds <= @sun_radius or db <= radius ->
        {:error, :observer_inside_occultation_body}

      db - radius > ds + @sun_radius ->
        if index, do: {:ok, 1.0, @zero}, else: {:ok, {1.0, 1.0, 1.0}}

      db + radius >= ds - @sun_radius ->
        {:error, :occultation_depth_order_unresolved}

      true ->
        sa = @sun_radius / ds
        sb = radius / db
        dot = V.dot(source, occ) / (ds * db)
        {outer, inner} = cosine_margins(sa, sb, dot)

        if index do
          # u and v point from the observer to the two centres. Differentiating
          # their normalized dot product and the apparent angular radii gives
          # two coefficients in this basis, including the moving observer.
          u = V.scale(source, 1 / ds)
          v = V.scale(occ, 1 / db)
          size = if index == 1, do: sa - sb, else: sb - sa

          cond do
            index != 0 and abs(size - inner) <= 1.0e-14 ->
              {:error, :undefined_gradient}

            # A refined extremum can be a few microseconds off a branch
            # switch. Check the original metre-scale stencil in that case.
            index != 0 and
                abs(size - inner) <= 0.001 * (1 / ds + 1 / db) / :math.sqrt(1 - sb * sb) ->
              {:error, :near_contact_switch}

            index != 0 and size > inner ->
              grad = V.subtract(V.scale(u, sa / ds), V.scale(v, sb / db))
              {:ok, size, if(index == 1, do: grad, else: V.scale(grad, -1))}

            true ->
              sign = if index == 0, do: -1, else: 1
              ratio = :math.sqrt((1 - sb * sb) / (1 - sa * sa))
              x = (sa * (sign * sb - sa * ratio) - dot) / ds + 1 / db
              y = (sb * (sign * sa - sb / ratio) - dot) / db + 1 / ds
              {:ok, if(index == 0, do: outer, else: inner), V.add(V.scale(u, x), V.scale(v, y))}
          end
        else
          {:ok, {outer, max(sa - sb, inner), max(sb - sa, inner)}}
        end
    end
  end

  @doc """
  Visible fraction and optional position gradient (1/km) for one or two foreground
  spheres. At exactly concentric equal discs the zero subgradient is used.
  """
  def lighting(r, sun, bodies, gradient? \\ false)
  def lighting(_r, _sun, [_, _, _ | _], _), do: {:error, :unsupported_occulter_count}

  def lighting(r, sun, bodies, gradient?) do
    s = V.subtract(sun, r)
    ds = V.norm(s)

    if ds <= @sun_radius do
      {:error, :observer_inside_occultation_body}
    else
      u = V.scale(s, 1 / ds)
      sa = @sun_radius / ds

      hits =
        Enum.reduce_while(bodies, [], fn {o, radius}, hits ->
          q = V.subtract(o, r)
          db = V.norm(q)

          cond do
            db <= radius ->
              {:halt, {:error, :observer_inside_occultation_body}}

            db - radius > ds + @sun_radius ->
              {:cont, hits}

            db + radius >= ds - @sun_radius ->
              {:halt, {:error, :occultation_depth_order_unresolved}}

            true ->
              v = V.scale(q, 1 / db)
              sb = radius / db
              dot = V.dot(u, v)

              {outer, _} = cosine_margins(sa, sb, dot)

              if outer > 0 do
                {:cont, hits}
              else
                a = :math.asin(sa)
                b = :math.asin(sb)
                sep = :math.atan2(V.norm(V.cross(u, v)), dot)
                if sep <= b - a, do: {:halt, :total}, else: {:cont, [{b, sep, v, db} | hits]}
              end
          end
        end)

      case hits do
        [] ->
          {1.0, @zero}

        :total ->
          {0.0, @zero}

        {:error, _} = error ->
          error

        [hit] ->
          single(:math.asin(sa), u, ds, hit, gradient?)

        [first, second] ->
          combined(r, sun, bodies, :math.asin(sa), u, ds, first, second, gradient?)
      end
    end
  end

  defp single(a, _, _, {b, d, _, _}, false), do: {fraction(a, b, d), @zero}

  defp single(a, u, ds, {b, d, v, db}, true) do
    ga = V.scale(u, :math.tan(a) / ds)
    gb = V.scale(v, :math.tan(b) / db)

    cond do
      d >= a + b ->
        {1.0, @zero}

      d <= b - a ->
        {0.0, @zero}

      d <= a - b ->
        {fraction(a, b, d),
         V.add(V.scale(ga, 2 * b * b / (a * a * a)), V.scale(gb, -2 * b / (a * a)))}

      true ->
        {nu, alpha, beta, h} = lens(a, b, d)
        normal = V.cross(u, v)
        n = V.scale(normal, 1 / V.norm(normal))
        gd = V.add(V.scale(V.cross(n, u), 1 / ds), V.scale(V.cross(v, n), 1 / db))
        area = :math.pi() * a * a

        g =
          V.add(
            V.scale(ga, 2 * (1 - nu) / a - 2 * a * alpha / area),
            V.scale(gb, -2 * b * beta / area)
          )

        {nu, V.add(g, V.scale(gd, 2 * h / area))}
    end
  end

  defp combined(r, sun, bodies, a, u, ds, {b, d, v, _} = first, {c, e, w, _} = second, gradient?) do
    # Azimuthal equidistant projection about the solar centre. Choose the
    # first disc on +x; a concentric disc has no preferred azimuth.
    n = V.cross(u, v)
    m = V.cross(u, w)
    phi = :math.atan2(V.dot(u, V.cross(n, m)), V.dot(n, m))
    x = e * :math.cos(phi)
    y = e * :math.sin(phi)

    if (x - d) * (x - d) + y * y >= (b + c) * (b + c) do
      {p, g} = single(a, u, ds, first, gradient?)
      {q, h} = single(a, u, ds, second, gradient?)
      {max(0.0, p + q - 1), V.add(g, h)}
    else
      discs = [{0.0, 0.0, 1.0}, {d / a, 0.0, b / a}, {x / a, y / a, c / a}]
      nu = Orbital.Astro.Environment.Shadow.DiscUnion.visible(discs)

      grad =
        if gradient? do
          for i <- 0..2 do
            h = 1.0e-4
            {plus, _} = lighting(put_elem(r, i, elem(r, i) + h), sun, bodies)
            {minus, _} = lighting(put_elem(r, i, elem(r, i) - h), sun, bodies)
            (plus - minus) / (2 * h)
          end
          |> List.to_tuple()
        else
          @zero
        end

      {nu, grad}
    end
  end
end
