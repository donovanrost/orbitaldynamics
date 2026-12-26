defmodule Orbital.Conjunction.CloseApproachTest do
  use ExUnit.Case, async: true
  alias Orbital.Conjunction.CloseApproach, as: C

  defp track(z), do: {C.segment({{7000, 0, z}, {0, 7, 0}}, {{7000, 70, z}, {0, 7, 0}}, 10)}

  test "rejects malformed, overlapping, unordered and falsely complete pieces" do
    pv = {{7000, 0, 0}, {0, 7, 0}}
    piece = {0, pv, 0.6, pv}
    full = {0, true, [{0, pv, 1, pv}]}

    cat = %{
      states: :binary.copy(<<0>>, 144),
      status: <<0, 0, 0>>,
      shape: {1, 3, 6},
      ids: ["object"],
      radius_km: 1
    }

    for records <- [
          [full, full],
          [{1, false, []}, full],
          [{2, false, []}],
          [{-1, false, []}],
          [{0, :unknown, []}],
          [{0, true, []}],
          [{0, true, [piece]}],
          [{0, true, [piece, {0.7, pv, 1, pv}]}],
          [{0, false, [piece, {0.5, pv, 1, pv}]}],
          [{0, false, [{0, pv, 0, pv}]}],
          [{0, false, [{0, pv, 2, pv}]}],
          [{0, false, [{0, pv, 1, {{0, 0, 0}, {0, nil, 0}}}]}],
          [{0, false, :bad}],
          [0]
        ] do
      assert {:error, :invalid_catalog} =
               C.prepare(Map.put(cat, :breaks, %{0 => records}), [0, 1, 2])
    end
  end

  test "packed cull bounds the actual displaced trajectory, even between samples" do
    states =
      for z <- [0, 2, 1, 2, 50], t <- [0, 10], into: <<>> do
        <<6995 + t::little-float-64, 7 * t::little-float-64, z::little-float-64,
          1.0::little-float-64, 7.0::little-float-64, 0.0::little-float-64>>
      end

    catalog = %{
      states: states,
      status: <<0, 0, 0, 0, 0, 0, 0, 1, 0, 0>>,
      shape: {5, 2, 6},
      ids: ~w(before after padded failed far),
      radius_km: 0.1,
      ellipsoid_km: {0.1, 0.1, 0.05}
    }

    assert {:ok, c} = C.prepare(catalog, [0, 10])
    nominal = track(0)
    post = track(2)
    s = C.cull(c, nominal, [post])
    assert s.coverage_gaps == ["failed"]
    assert length(s.intervals) == 3
    assert %{hits: [%{id: "before"}]} = C.screen(c, nominal, s)

    assert %{status: :conflict, hits: [%{id: "after", inside_at_tca: true, time_s: t}]} =
             r = C.screen(c, post, s)

    assert_in_delta t, 5, 1.0e-10
    assert r == C.screen(c, post, C.cull(c, post, []))
    assert C.screen(c, track(1.5), s).status == :coverage_gap
    assert {:error, _} = C.prepare(%{catalog | states: ""}, [0, 10])
  end

  test "interior closest approach of two curved circular-orbit interpolants" do
    # Equatorial and polar orbits cross the same node between the grid knots.
    alias Orbital.Foundation.{CentralBody, Vector3}

    orbit = fn r, axis ->
      n = :math.sqrt(CentralBody.earth().mu_km3_s2 / r ** 3)

      for t <- [0, 120] do
        a = n * (t - 94.18)
        u = {:math.cos(a), :math.sin(a), 0.0}
        v = {-:math.sin(a), :math.cos(a), 0.0}
        rotate = fn {x, y, z} -> if axis == :polar, do: {x, z, y}, else: {x, y, z} end
        {Vector3.scale(rotate.(u), r), Vector3.scale(rotate.(v), r * n)}
      end
    end

    [left, right] = p = orbit.(7000, :equatorial)
    q = orbit.(7000.01, :polar)

    packed =
      for {r, v} <- q,
          x <- Tuple.to_list(r) ++ Tuple.to_list(v),
          into: <<>>,
          do: <<x::little-float-64>>

    primary = {C.segment(left, right, 120)}

    {:ok, c} =
      C.prepare(
        %{
          states: packed,
          shape: {1, 2, 6},
          status: <<0, 0>>,
          ids: ["polar"],
          radius_km: 0.010001
        },
        [0, 120]
      )

    # Independent Hermite basis and dense grid followed by interval minimization.
    pos = fn [{r, v}, {s, w}], t ->
      u = t / 120

      [
        Vector3.scale(r, (1 + 2 * u) * (1 - u) ** 2),
        Vector3.scale(s, u * u * (3 - 2 * u)),
        Vector3.scale(v, 120 * u * (1 - u) ** 2),
        Vector3.scale(w, 120 * u * u * (u - 1))
      ]
      |> Enum.reduce(&Vector3.add/2)
    end

    dist = fn t -> Vector3.norm(Vector3.subtract(pos.(p, t), pos.(q, t))) end
    assert dist.(0) > c.radius and dist.(120) > c.radius
    t = Enum.min_by(0..12000, &dist.(&1 / 100)) / 100

    {a, b} =
      Enum.reduce(1..55, {t - 0.01, t + 0.01}, fn _, {a, b} ->
        x = (2 * a + b) / 3
        y = (a + 2 * b) / 3
        if dist.(x) < dist.(y), do: {a, y}, else: {x, b}
      end)

    assert %{hits: [hit]} = C.screen(c, primary, C.cull(c, primary, []))
    assert_in_delta hit.time_s, (a + b) / 2, 1.0e-6
    assert_in_delta hit.miss_km, dist.((a + b) / 2), 1.0e-9
  end
end
