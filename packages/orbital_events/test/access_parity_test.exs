defmodule Orbital.Events.AccessParityTest do
  use ExUnit.Case, async: false
  alias Orbital.Events.{Access, AccessCase}
  alias Orbital.Events.Events.Products
  alias Orbital.Foundation.{CentralBody, Epoch}
  alias Orbital.Astro.AccessGeometry

  defp traced_outputs(session, tr, source, site, native?) do
    mfas = [
      {Access.Native, :ground, 4},
      {Access.Native, :sampled, 4},
      {AccessGeometry, :elevation, 3}
    ]

    for mfa <- mfas, do: assert(1 == :trace.function(session, mfa, true, [:call_count]))
    outputs = AccessCase.outputs(tr, source, site)

    counts =
      for mfa <- mfas do
        {:call_count, n} = :trace.info(session, mfa, :call_count)
        :trace.function(session, mfa, false, [:call_count])
        n
      end

    # Every nil result replays scalar elevation, even for a no-pass arc.
    if native? do
      assert counts == [3, 5, 0]
    else
      assert [0, 0, scalar] = counts
      assert scalar > 0
    end

    assert Enum.all?(List.flatten(outputs), &match?({:ok, _}, &1))
    outputs
  end

  test "split epochs, both search policies and all detector modes reproduce scalar evidence" do
    Code.ensure_loaded!(Access.Native)
    Code.ensure_loaded!(AccessGeometry)
    session = :trace.session_create(:access_batch, self(), [])
    on_exit(fn -> :trace.session_destroy(session) end)

    hill =
      Orbital.Foundation.SurfaceSite.new!("hill", 45, 30,
        altitude_km: 0.5,
        minimum_elevation_deg: 10.0
      )

    for {inclination, site, count} <- [{0.0, AccessCase.site(30), 201}, {51.6, hill, 1441}],
        source <- [:synthetic, :nominal, AccessCase.series(), AccessCase.series(subdaily: [])],
        scale <- [:utc, :tai, :tdb] do
      {tr, tl} = AccessCase.arc(scale, source, count, inclination)
      ref = AccessCase.reference(tl)
      input = Access.prepare(tr.states, tl)
      assert input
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

      assert traced_outputs(session, tr, tl, site, true) ===
               traced_outputs(session, tr, ref, site, false)

      cache = Products.surface_samples(tr, tl)

      assert Products.access(tr, ground_station: site, earth_orientation: cache) ===
               Products.access(tr, ground_station: site, earth_orientation: ref)
    end
  end

  test "a fixed continuous UT1 offset stays on the scalar path" do
    alias Orbital.Astro.EarthOrientation.Timeline
    {tr, tl} = AccessCase.arc(:tai, AccessCase.series())
    {:ok, p, _} = Timeline.parameters(tl, hd(tr.states).epoch)
    assert {_, _} = p.ut1_tai
    {:ok, fixed} = Timeline.for_states(p, tr.states)
    refute Access.prepare(tr.states, fixed)
    assert AccessCase.outputs(tr, fixed) === AccessCase.outputs(tr, AccessCase.reference(fixed))
  end

  test "an unavailable rotation replays the precise public failure" do
    alias Orbital.Astro.EarthOrientation.Timeline
    series = AccessCase.series()
    at = fn day -> Epoch.new!(trunc((day - 51544.5) * 86400), :utc) end
    {:ok, tl} = Timeline.prepare(series, at.(61367), at.(61379), predicted: :reject)
    {tr, _} = AccessCase.arc(:utc, :synthetic, 2)

    for {first, last, source} <- [
          {at.(61367), at.(61370), tl},
          {at.(61367), Epoch.add(at.(61367), 60),
           elem(Timeline.prepare(:nominal, at.(61367), at.(61367)), 1)}
        ] do
      [a, b] = tr.states
      path = %{tr | states: [%{a | epoch: first}, %{b | epoch: last}]}

      result = fn input ->
        Products.access(path, ground_station: AccessCase.site(30), earth_orientation: input)
      end

      assert {:error, _} = failure = result.(source)
      assert result.(AccessCase.reference(source)) === failure
    end
  end

  test "the packed TT rotation is available independently of public detector scale validation" do
    {tr, tl} = AccessCase.arc(:tt, :nominal)
    site = AccessCase.site(30)
    constants = AccessGeometry.site(site, CentralBody.earth())
    {data, model} = Access.prepare(tr.states, tl)

    {values, _} =
      Access.Native.sampled(data, model, Access.location(constants, site), {1, 1.0e-6, 64})

    assert values ===
             Enum.map(tr.states, fn state ->
               {:ok, e} = AccessGeometry.elevation(state, constants, tl)
               e
             end)
  end

  test "the product clamps large requested tolerances and shares work across catalog chunks" do
    {tr, tl} = AccessCase.arc(:tdb, :synthetic)
    stations = Enum.map(-9..9, &AccessCase.site(&1 * 10))
    opts = [earth_orientation: tl, root_tolerance_s: 99.0]

    assert Products.access_many(tr, stations, opts) ===
             Enum.map(stations, fn s ->
               Products.access(tr,
                 ground_station: s,
                 earth_orientation: AccessCase.reference(tl),
                 root_tolerance_s: 6.0
               )
             end)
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
