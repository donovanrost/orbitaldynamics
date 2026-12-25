defmodule Orbital.Astro.SubdailyTest do
  use ExUnit.Case, async: true
  alias Orbital.Astro.EarthOrientation.Subdaily
  @cases File.read!("test/fixtures/iers_subdaily/cases.json") |> JSON.decode!()
  @day 86400

  defp close(xs, ys, tol) do
    assert length(xs) == length(ys)
    for {x, y} <- Enum.zip(xs, ys), do: assert_in_delta(x, y, tol)
  end

  test "IERS Conventions header cases in microarcseconds and microseconds" do
    [day, h] = @cases["cnmtx"]
    close(partials(day), h, 1.0e-9)
    [day, xyz] = @cases["ocean"]
    close(Enum.take(Tuple.to_list(Subdaily.ocean(day)), 3), xyz, 2.0e-9)
    [day, xy] = @cases["polar"]
    {x, y, _, _, _, _, _} = Subdaily.libration([:polar_libration], (day - 51544.5) * @day)
    # The published examples and double precision fundamental arguments
    # differ below a millionth of a microarcsecond or microsecond.
    close([x, y], xy, 1.0e-6)

    for [day, ul] <- @cases["ut1"] do
      {_, _, _, _, u, du, lod} = Subdaily.libration([:ut1_libration], (day - 51544.5) * @day)
      close([u, lod], ul, 1.0e-6)
      assert abs(lod + du) > 0.1 and abs(lod + du) < 0.3
    end
  end

  test "combined correction stays within the measured ten-day error envelope" do
    first = 765_432_100
    components = Subdaily.default() ++ [:ut1_libration]
    table = Subdaily.prepare(components, first, first + 10 * @day, 1800)

    for i <- 0..4000 do
      t = first + i * 211
      {{x, y, u}, {dx, dy, du}} = Subdaily.evaluate(components, t)
      {{xp, yp, up}, {dxp, dyp, dup}} = Subdaily.sample(components, table, t, true)
      close([x, y], [xp, yp], 8.0e-10)
      assert_in_delta u, up, 4.1e-11
      assert max(abs(dx - dxp), abs(dy - dyp)) * :math.pi() / 648_000 < 8.0e-18
      assert abs(du - dup) * 7.292115146706979e-5 < 8.0e-18
    end
  end

  defp rows(name) do
    for line <- File.stream!("priv/earth_orientation/#{name}.txt") do
      for token <- String.split(line), do: elem(Float.parse(token), 0)
    end
  end

  # Independent, uncontracted IERS CNMTX calculation. Sample all three epochs
  # before taking the sums and differences (see IERS_CONVENTIONS_LICENSE).
  defp partials(day) do
    lines = rows("ocean")

    for {m, [a, b, c, d, e, f]} <- [
          {1, [0.0298, 0.1408, 0.0805, 0.6002, 0.3025, 0.1517]},
          {2, [0.0200, 0.0905, 0.0638, 0.3476, 0.1645, 0.0923]}
        ],
        reduce: [] do
      acc ->
        [{am, bm}, {az, bz}, {ap, bp}] =
          for k <- -1..1 do
            for [order, h, p, w] <- lines, order == m, reduce: {0.0, 0.0} do
              {x, y} ->
                angle =
                  p - rem(2 + m, 2) * :math.pi() / 2 +
                    :math.fmod(w * (day - 2 * k - 37076.5), 2 * :math.pi())

                {x + h * :math.cos(angle), y - h * :math.sin(angle)}
            end
          end

        acc ++
          [
            a * az,
            a * bz,
            b * az - c * (ap + am),
            b * bz - c * (bp + bm),
            d * az - e * (ap + am) + f * (bp - bm),
            d * bz - e * (bp + bm) - f * (ap - am)
          ]
    end
  end

  defp literal(day) do
    h = partials(day)

    for pair <- Enum.chunk_every(rows("orthoweights"), 2) do
      Enum.sum(Enum.zip_with(h, List.flatten(pair), &Kernel.*/2))
    end
  end

  test "precontracted ocean response and derivative match the three-epoch calculation" do
    for day <- [40000.1, 47100, 51544.5, 54964, 60415.25, 72000.75] do
      {values, rates} = Enum.split(Tuple.to_list(Subdaily.ocean(day)), 3)
      close(values, literal(day), 5.0e-8)
      h = 1 / 16384

      close(
        rates,
        Enum.zip_with(literal(day + h), literal(day - h), &((&1 - &2) / (2 * h))),
        0.002
      )
    end
  end

  test "half-hour interpolation of each correction tracks the direct model and its derivative" do
    first = 765_432_100

    for c <- [[:ocean_tides], [:polar_libration], [:ut1_libration], Subdaily.default()] do
      table = Subdaily.prepare(c, first, first + 86400, 1800)

      for k <- 0..120 do
        tt = first + k * 719
        {v, r} = Subdaily.evaluate(c, tt)
        {w, s} = Subdaily.sample(c, table, tt, true)
        {x, y, u} = v
        {xp, yp, up} = w
        close([x, y], [xp, yp], 1.0e-9)
        assert_in_delta u, up, 5.0e-11
        close(Tuple.to_list(r), Tuple.to_list(s), 4.0e-12)
        {a, _} = Subdaily.evaluate(c, tt + 10)
        {b, _} = Subdaily.evaluate(c, tt - 10)

        close(
          Tuple.to_list(r),
          Enum.zip_with(Tuple.to_list(a), Tuple.to_list(b), &((&1 - &2) / 20)),
          1.0e-13
        )
      end
    end
  end
end
