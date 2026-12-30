defmodule Orbital.Astro.ForceModels.DragEvidenceTest do
  use ExUnit.Case, async: false
  alias Orbital.Astro.Environment.ExponentialAtmosphereProvider, as: Atmosphere
  alias Orbital.Astro.ForceModels.AtmosphericDrag, as: Drag
  alias Orbital.Astro.Propagators.TwoBodyDrag
  alias Orbital.Astro.Scenario
  alias Orbital.Foundation.{CentralBody, Epoch, Frame, Spacecraft, StateVector}

  @native {Drag.Native, :drag_terms, 5}
  @scalar {Drag, :terms, 4}

  defp inputs do
    state =
      StateVector.new!(
        {7000.0, -0.0, 0.0},
        {0.0, 7.55, 0.0},
        Epoch.new!(820_497_600, :tdb),
        Frame.earth_inertial_j2000()
      )

    craft = Spacecraft.new!(:probe, 250, area_m2: 2, drag_coefficient: 2.2)
    [state, craft, CentralBody.earth(), []]
  end

  defp bytes(term), do: :erlang.term_to_binary(term, [:deterministic])

  defp trace(call) do
    for {mod, _, _} = mfa <- [@native, @scalar] do
      {:module, ^mod} = call.(:code, :ensure_loaded, [mod])
      1 = call.(:erlang, :trace_pattern, [mfa, true, [:call_count]])
    end
  end

  defp counts(call) do
    for mfa <- [@native, @scalar] do
      {:call_count, n} = call.(:erlang, :trace_info, [mfa, :call_count])
      n
    end
  end

  test "public evidence and preset provenance dispatch once, never per RK stage" do
    call = &apply/3
    trace(call)

    try do
      [s, sc, body, _] = inputs()
      assert {:ok, _} = Drag.evaluate(s, sc, body)
      assert counts(call) == [1, 0]

      assert {:ok, _} =
               TwoBodyDrag.propagate(
                 Scenario.new!(:probe, sc, s, duration_s: 120, output_step_s: 60)
               )

      assert counts(call) == [2, 0]
      assert {:ok, _} = Drag.evaluate(%{s | position_km: {7000, 0, 0}}, sc, body)
      assert counts(call) == [2, 1]
    after
      for mfa <- [@native, @scalar], do: :erlang.trace_pattern(mfa, false, [:call_count])
    end
  end

  test "configured products and signed components match the independent provider path" do
    [state, sc, body, _] = inputs()

    for radius <- [body.equatorial_radius_km, 7000.0, 1.0e6],
        speed <- [7.55, radius * 7.292115e-5],
        options <- [
          [],
          [reference_density_kg_m3: 0],
          [reference_altitude_km: 420, scale_height_km: 68]
        ],
        craft <- [sc, %{sc | drag_coefficient: 0}, %{sc | area_m2: 0}] do
      s = %{state | position_km: {radius, 0.0, -0.0}, velocity_km_s: {0.0, speed, -0.0}}
      opts = [atmosphere_provider: {Atmosphere, options}]
      {:ok, p} = Drag.prepare(opts, %{initial_state: s, spacecraft: craft, central_body: body})
      expected = Drag.evidence(%{p | exponential: nil}, s)
      assert bytes(Drag.evaluate(s, craft, body, opts)) == bytes(expected)
    end
  end

  test "an invalid prepared mass preserves the scalar exception" do
    [s, sc, body, _] = inputs()
    {:ok, p} = Drag.prepare([], %{initial_state: s, spacecraft: sc, central_body: body})
    assert_raise ArithmeticError, fn -> Drag.evidence(%{p | mass: 0.0, exponential: nil}, s) end
    assert_raise ArithmeticError, fn -> Drag.evidence(%{p | mass: 0.0}, s) end
  end

  test "provider overflow is rescued while evidence arithmetic outside the provider raises" do
    [s, sc, body, _] = inputs()

    assert {:error, {:environment_provider_error, :atmosphere_density_arithmetic}} =
             Drag.evaluate(s, sc, body,
               atmosphere_provider: {Atmosphere, [reference_altitude_km: 1.0e6]}
             )

    # Provider metadata is capped at 1e15. Overflow the acceleration only
    # after a valid, finite density and a representable squared speed.
    opts = [atmosphere_provider: {Atmosphere, [reference_density_kg_m3: 1.0e14]}]
    fast = %{s | velocity_km_s: {1.0e152, 0.0, 0.0}}
    context = %{initial_state: fast, spacecraft: sc, central_body: body}
    {:ok, p} = Drag.prepare(opts, context)

    assert_raise ArithmeticError, fn -> Drag.evidence(%{p | exponential: nil}, fast) end
    assert_raise ArithmeticError, fn -> Drag.evaluate(fast, sc, body, opts) end

    assert {:error, {:environment_provider_error, :atmosphere_density_arithmetic}} =
             Drag.acceleration(p, 0.0, fast.position_km, fast.velocity_km_s, nil)
  end

  defp worker do
    {:ok, peer, _} = :peer.start_link(%{connection: :standard_io, args: [~c"+S", ~c"2:2"]})
    :ok = :peer.call(peer, :code, :add_paths, [:code.get_path()])
    call = fn m, f, a -> :peer.call(peer, m, f, a) end
    trace(call)
    {peer, call}
  end

  @tag :integration
  @tag timeout: 90_000
  test "two local VMs exchange placement and retry a discarded evidence result" do
    {left, a} = worker()
    {right, b} = worker()

    try do
      refute a.(:os, :getpid, []) == b.(:os, :getpid, [])
      [s, sc, body, opts] = native = inputs()
      scalar = [%{s | velocity_km_s: {0, 7.55, 0}}, sc, body, opts]
      failed = [s, %{sc | area_m2: nil}, body, opts]
      cases = [native, scalar, failed]
      expected = bytes(Enum.map(cases, &apply(Drag, :evaluate, &1)))

      for placement <- [[a, b, a], [b, a, b]] do
        results = Enum.zip_with(placement, cases, fn run, args -> run.(Drag, :evaluate, args) end)
        assert bytes(results) == expected
      end

      assert {:ok, _} = a.(Drag, :evaluate, native)
      assert bytes(b.(Drag, :evaluate, native)) == bytes(apply(Drag, :evaluate, native))
      assert counts(a) == [2, 1]
      assert counts(b) == [2, 1]
    after
      :peer.stop(left)
      :peer.stop(right)
    end
  end
end
