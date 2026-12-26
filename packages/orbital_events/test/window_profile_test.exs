defmodule Orbital.Events.WindowProfileTest do
  use ExUnit.Case, async: true
  alias Orbital.Events.WindowMargins.Profile

  test "constant runs coalesce and coverage maxima are retained" do
    assert Profile.extrema([{0, -1}, {1, -1}, {2, -1}]) == []

    assert Profile.extrema([{0, -1}, {1, -2}, {2, -1}, {3, -1}, {4, -2}, {5, 0}]) ==
             [
               {:peak, 0, 1, 0, -1},
               {:valley, 1},
               {:peak, 1, 4, 2, -1},
               {:valley, 4},
               {:peak, 4, 5, 5, 0}
             ]
  end

  test "conditional Gaussian level sets on a parabola stay stable in the tail" do
    assert_in_delta Profile.cdf(-1), 0.158655253931457, 1.0e-14
    assert_in_delta Profile.quantile(-40, 0.5), 40.01731412676465, 1.0e-10
    f = fn t -> {:ok, -((t - 3) ** 2)} end
    peak = %{epoch_s: 3, margin: 0, sigma: 1, margin_in_sigmas: 0}
    assert {:ok, {t, _}} = Profile.maximum(f, 0, 8)
    assert_in_delta t, 3, 1.0e-6
    assert {:ok, span} = Profile.span(f, peak, {0, 8})
    assert_in_delta span.median_s, 2 * :math.sqrt(0.6744897501960817), 2.0e-6
    assert span.p05_s < span.median_s and span.p95_s > span.median_s
    refute span.clipped
    assert {:ok, %{clipped: true}} = Profile.span(f, peak, {2, 4})
  end
end
