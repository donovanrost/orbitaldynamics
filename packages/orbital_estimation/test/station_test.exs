defmodule Orbital.Estimation.StationTest do
  use ExUnit.Case, async: true
  alias Orbital.Astro.{EarthOrientation.Timeline, FrameTransform}
  alias Orbital.Estimation.{Matrix, Station}
  alias Orbital.Foundation.{CentralBody, Epoch, Frame, StateVector, SurfaceSite}

  def context do
    epoch = Epoch.new!(830_000_000.25, :utc)
    frame = Frame.earth_inertial_j2000()
    policy = Timeline.nominal()
    {:ok, tr} = FrameTransform.prepare(Frame.itrf(), frame, epoch, policy)
    p = FrameTransform.position(tr, {6900, 1200, 500})
    v = FrameTransform.position(tr, {-1.0, 6.0, 3.0})

    %{
      state: StateVector.new!(p, v, epoch, frame),
      central_body: CentralBody.earth(),
      frame_policy: policy,
      time_options: []
    }
  end

  defp evaluate(m, states) do
    {:ok, e} = Station.evaluate(m, states, m.parameters)
    e
  end

  test "Cartesian Jacobians, scales, bias columns and independent interval endpoints" do
    ctx = context()
    site = SurfaceSite.new!(:equator, 0, 0)

    for atmosphere <- [nil, %{dry_m: 2.3, wet_m: 0.07}],
        path <- [:downlink, :two_way],
        k <- [:range, :range_rate, :azel, :radec, :integrated_rate] do
      n = if k in [:azel, :radec], do: 2, else: 1
      bs = Enum.map(1..n, &{&1, 0.1})

      o =
        Station.new(k, site, ctx.state.epoch, List.duplicate(0, n), Matrix.identity(n),
          path: path,
          scaling: if(path == :two_way, do: :half),
          atmosphere: atmosphere,
          refraction: atmosphere != nil,
          biases: bs,
          interval: 10.0
        )

      {:ok, m} = Station.prepare(o, ctx)
      states = Map.new(m.epochs, &{&1, %{ctx.state | epoch: &1}})
      result = evaluate(m, states)

      for {epoch, rows} <- result.state_partials,
          {row, i} <- Enum.with_index(rows),
          {partial, j} <- Enum.with_index(row) do
        h = if j < 3, do: 0.001, else: 0.0001
        field = if j < 3, do: :position_km, else: :velocity_km_s

        pred = fn delta ->
          perturbed =
            update_in(states, [Access.key!(epoch), Access.key!(field)], fn x ->
              put_elem(x, rem(j, 3), elem(x, rem(j, 3)) + delta)
            end)

          Enum.at(evaluate(m, perturbed).predicted, i)
        end

        assert_in_delta partial, (pred.(h) - pred.(-h)) / (2 * h), 1.0e-8 + abs(partial) * 3.0e-7
      end

      assert result.parameter_partials[1] == hd(Matrix.identity(n))
    end
  end
end
