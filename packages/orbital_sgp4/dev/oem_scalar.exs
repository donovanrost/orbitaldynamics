Code.require_file("oem_source.exs", __DIR__)
alias Orbital.OrbitData.{Ephemeris, Catalog}
alias Orbital.Foundation.Epoch

for {method, degrees} <- [{"HERMITE", [3, 5, 7]}, {"LAGRANGE", [5, 7, 9]}], d <- degrees do
  {:ok, s} =
    Catalog.ingest([{"a", OemSource.source(method, d), %{format: :oem, namespace: "OWNER"}}],
      source: "benchmark"
    )

  {:ephemeris, e} = Catalog.entry(s, 0).orbit
  epochs = for i <- 0..1439, do: Epoch.add(OemSource.origin(), 60 * i + 30)
  run = fn -> Enum.each(epochs, fn t -> {:ok, _} = Ephemeris.evaluate(e, t) end) end
  run.()
  times = for _ <- 1..5, do: elem(:timer.tc(run), 0)

  errors =
    for {t, i} <- Enum.with_index(epochs) do
      {:ok, state} = Ephemeris.evaluate(e, t)
      [x, y | _] = OemSource.pv(i * 60 + 30)

      Orbital.Foundation.Vector3.norm(
        Orbital.Foundation.Vector3.subtract(state.position_km, {x, y, 0.0})
      )
    end

  IO.inspect({method, d, 1.44e9 / Enum.at(Enum.sort(times), 2), Enum.max(errors)})
end
