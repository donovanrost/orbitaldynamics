defmodule Orbital.Events.AccessParityTest do
  use ExUnit.Case, async: true
  alias Orbital.Events.{Access, AccessCase}
  alias Orbital.Events.Events.Products
  alias Orbital.Foundation.{CentralBody, Epoch}
  alias Orbital.Astro.AccessGeometry

  test "split epochs, both search policies and all detector modes reproduce scalar evidence" do
    for source <- [:synthetic, :nominal, AccessCase.series(), AccessCase.series(subdaily: [])],
        scale <- [:utc, :tai, :tdb] do
      {tr, tl} = AccessCase.arc(scale, source)
      ref = AccessCase.reference(tl)
      input = Access.prepare(tr.states, tl)
      assert input
      site = AccessCase.site(30)
      constants = AccessGeometry.site(site, CentralBody.earth())

      opts = [
        max_check_step_s: 60.0,
        time_tolerance_s: 0.001,
        max_iterations: 64,
        max_evaluations: 100_000
      ]

      assert [{_, [_ | _], _, values}] =
               Access.ground(input, [Access.location(constants, site)], opts)

      expected =
        for state <- tr.states, into: <<>> do
          {:ok, e} = AccessGeometry.elevation(state, constants, ref)
          <<e::float-native>>
        end

      assert values == expected

      for {native, scalar} <- Enum.zip(AccessCase.outputs(tr, tl), AccessCase.outputs(tr, ref)) do
        assert native === scalar
      end

      cache = Products.surface_samples(tr, tl)

      assert Products.access(tr, ground_station: site, earth_orientation: cache) ===
               Products.access(tr, ground_station: site, earth_orientation: ref)
    end
  end

  test "admission limits, clipped endpoints and a shared source boundary" do
    {tr, tl} = AccessCase.arc(:tdb, :synthetic, 10_000)
    opts = [ground_station: AccessCase.site(0), earth_orientation: tl]
    assert {:ok, [_ | _]} = Products.access(tr, opts)
    [a, b, c | _] = tr.states

    for states <- [[a, b], [b, c]] do
      assert {:ok, [event]} = Products.access(%{tr | states: states}, opts)
      assert event.metadata.start_boundary == "scan_or_search_clip"
      assert event.metadata.end_boundary == "scan_or_search_clip"
      assert event.ends_at == Epoch.new!(Epoch.to_seconds(List.last(states).epoch))
    end

    for states <- [
          [a, a],
          [a, %{b | epoch: %{b.epoch | scale: :tai}}],
          [a, %{b | frame: Orbital.Foundation.Frame.gcrf()}]
        ] do
      assert {:error, _} = Products.access(%{tr | states: states}, opts)
    end
  end
end
