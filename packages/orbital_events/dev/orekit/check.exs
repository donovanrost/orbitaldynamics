Code.require_file("../crosslink_support.exs", __DIR__)
alias Orbital.Events.Crosslink, as: C
alias CrosslinkExample, as: E
a = E.track(E.orbit(0, 0))
b = E.track(E.orbit(1.2, 0.2))
sky = C.environment(0, 1, [{{0, 0, 1}, {1.5e8, 0, 0}, {0, 380_000, 0}}])

for {id, m} <- [
      {"los", C.new!(height: 80)},
      {"sun",
       C.new!(
         height: nil,
         left: [
           kind: :fixed,
           cone: :math.pi(),
           mount: {1, 0, 0, 0},
           attitude: {:inertial, {1, 0, 0, 0}},
           sun: 1.55
         ]
       )}
    ] do
  expected =
    for line <- File.stream!(Path.join(__DIR__, "edges.txt")),
        [name, v] = String.split(line),
        name == id,
        do: String.to_float(v)

  times =
    for w <- C.scan(m, a, b, sky, time_tolerance_s: 1.0e-9).windows,
        t <- [w.start_s, w.end_s],
        t > 0 and t < 86400,
        do: t

  if length(expected) != length(times) or
       Enum.zip_with(times, expected, &abs(&1 - &2)) |> Enum.max() > 1.0e-6,
     do: raise("unexpected edge mismatch")

  IO.inspect(
    {id, length(expected), length(times),
     Enum.zip_with(times, expected, &abs(&1 - &2)) |> Enum.max()}
  )
end
