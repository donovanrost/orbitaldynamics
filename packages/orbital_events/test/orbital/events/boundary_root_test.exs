defmodule Orbital.Events.BoundaryRootTest do
  use ExUnit.Case, async: true
  alias Orbital.Events.BoundaryRoot

  @controls %{root_tolerance_s: 1.0e-6, root_max_iterations: 64}

  test "retains opposite signs and evaluates the published midpoint" do
    margin = fn x -> x * x * x - 2 end

    assert {:ok, {left, gl}, {right, gr}, epoch, value, n, count} =
             BoundaryRoot.chandrupatla(
               fn x -> {:ok, margin.(x)} end,
               {0.0, -2.0},
               {2.0, 6.0},
               @controls
             )

    assert gl <= 0 and gr >= 0
    assert right - left <= @controls.root_tolerance_s
    assert_in_delta epoch, (left + right) / 2, 1.0e-15
    assert value == margin.(epoch)
    assert count == n + 1
    assert count < 20
  end

  test "exact samples avoid new evaluations and failures stay typed" do
    fail = fn _ -> flunk("unexpected evaluation") end

    assert {:ok, {1, 0}, {1, 0}, 1, 0, 0, 0} =
             BoundaryRoot.chandrupatla(fail, {0, -1}, {1, 0}, @controls)

    assert {:error, :not_bracketed} = BoundaryRoot.chandrupatla(fail, {0, 1}, {1, 1}, @controls)

    assert {:error, :root_epoch_resolution_insufficient} =
             BoundaryRoot.chandrupatla(fail, {1.0, -1}, {1.0000000000000002, 1}, %{
               @controls
               | root_tolerance_s: 1.0e-18
             })

    assert {:error, {:root_refinement_not_converged, _}} =
             BoundaryRoot.chandrupatla(fn x -> {:ok, x * x - 2} end, {0, -2}, {2, 2}, %{
               @controls
               | root_max_iterations: 1
             })

    assert {:error, :missing_geometry} =
             BoundaryRoot.chandrupatla(
               fn _ -> {:error, :missing_geometry} end,
               {0, -1},
               {1, 1},
               @controls
             )
  end
end
