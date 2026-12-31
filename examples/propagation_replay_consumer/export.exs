# Scalar states for the independent Python reference.
Code.require_file("ground.exs", __DIR__)
alias Orbital.Astro.{FrameTransform, Propagators.Numerical, Environment.Ephemeris}
alias Orbital.Foundation.{Epoch, Frame}
[out] = System.argv()

for origin <- [0, 820_497_600] do
  {sc, forces, sun} = PropagationReplay.inputs(origin)
  {_, tl} = PropagationReplay.timeline(origin)
  {:ok, tr} = Numerical.reference(sc, forces, PropagationReplay.integrator(), :uniform)
  dense = tr.assumptions.dense_ephemeris
  a = sc.initial_state.epoch
  line = fn fields -> [Enum.map_join(fields, ",", &to_string/1), "\n"] end

  state = fn dt ->
    {:ok, y} = Numerical.DenseEphemeris.at(dense, Epoch.add(a, dt))
    Tuple.to_list(y.position_km) ++ Tuple.to_list(y.velocity_km_s)
  end

  rows =
    for t <- Enum.sort(Enum.to_list(0..6000//60) ++ [0.125, 610.25, 1234.567, 5999.9]),
        do: line.([t | state.(t)])

  File.write!(Path.join(out, "expected.#{origin}.csv"), rows)

  second =
    for t <- 0..6000 do
      tt = Epoch.diff(Epoch.convert!(Epoch.add(a, t), :tt), Epoch.new!(origin, :tt))
      line.([t, tt] ++ state.(t) ++ Tuple.to_list(Ephemeris.position(sun, origin + t)))
    end

  File.write!(Path.join(out, "seconds.#{origin}"), second)

  frames =
    for y <- tr.states do
      {:ok, p} = FrameTransform.Tree.scalar(y.frame, Frame.itrf(), y.epoch, tl)
      {r, v} = FrameTransform.apply(p, y.position_km, y.velocity_km_s)
      line.(Tuple.to_list(r) ++ Tuple.to_list(v))
    end

  File.write!(Path.join(out, "frames.#{origin}"), frames)

  power =
    for [l, r] <- Enum.chunk_every(PropagationReplay.edges(a), 2, 1, :discard) do
      time = PropagationReplay.at(a, l + (r - l) / 2)
      line.([l, r] ++ state.(Epoch.diff(time, a)) ++ Tuple.to_list(Ephemeris.at(sun, time)))
    end

  File.write!(Path.join(out, "power.#{origin}"), power)
end
