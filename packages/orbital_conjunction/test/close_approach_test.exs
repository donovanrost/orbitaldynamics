defmodule Orbital.Conjunction.CloseApproachTest do
  use ExUnit.Case, async: true
  alias Orbital.Conjunction.CloseApproach, as: C

  defp track(z), do: {C.segment({{7000, 0, z}, {0, 7, 0}}, {{7000, 70, z}, {0, 7, 0}}, 10)}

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
end
