# ERL_FLAGS='+S 1:1' mix run dev/kinematic_bench.exs from orbital_astro
# Times are median microseconds per call followed by the five warmed samples.
alias Orbital.Astro.{EarthOrientation, FrameTransform}
alias EarthOrientation.{Series, Timeline, CIPTable, Subdaily}
alias Orbital.Foundation.{Epoch, Frame}
:erlang.process_flag(:min_heap_size, 1_000_000)
{:ok, s} = Series.parse(File.read!("test/fixtures/earth_orientation/observed_2024.txt"))
a = Epoch.new!((60401 - 51544.5) * 86400, :utc)
b = Epoch.add(a, 864_000)
{:ok, tl} = Timeline.prepare(s, a, b)
{:ok, pre} = Timeline.preflight(s, a, b, [])
{:ok, p} = Series.parameters(s, a, :allow)
g = Frame.gcrf()
i = Frame.itrf()
x = {7000, 100, 200}
v = {0, 7.5, 1}
f = tl.cip.first_tt_s
l = tl.cip.last_tt_s
epochs = for j <- 1..2000, do: Epoch.add(a, j * 431.97)

measure = fn label, items, n, fun ->
  run = fn -> for _ <- 1..n, do: Enum.each(items, fun) end
  run.()

  samples =
    for _ <- 1..5 do
      :erlang.garbage_collect()
      elem(:timer.tc(run), 0) / (length(items) * n)
    end

  IO.inspect({label, Enum.at(Enum.sort(samples), 2), samples})
end

for {name, fun} <- [
      position: &Timeline.position_at(tl, &1, g),
      state: &Timeline.rotation_at(tl, &1, g),
      pos_apply: fn e ->
        {:ok, r} = Timeline.position_at(tl, e, g)
        EarthOrientation.position(r, x, :forward)
      end,
      state_apply: fn e ->
        {:ok, r} = Timeline.rotation_at(tl, e, g)
        EarthOrientation.state(r, x, v, :forward)
      end,
      forward: fn e ->
        {:ok, r} = FrameTransform.prepare(g, i, e, tl)
        FrameTransform.apply(r, x, v)
      end,
      inverse: fn e ->
        {:ok, r} = FrameTransform.prepare(i, g, e, tl)
        FrameTransform.apply(r, x, v)
      end,
      daily_pos: &Series.lookup(%{s | subdaily: []}, &1, :allow, :position, nil),
      daily_state: &Series.lookup(%{s | subdaily: []}, &1, :allow, :state, nil),
      corr_pos:
        &Subdaily.sample(s.subdaily, tl.corrections, Epoch.to_seconds(&1) + 69.184, false),
      corr_state:
        &Subdaily.sample(s.subdaily, tl.corrections, Epoch.to_seconds(&1) + 69.184, true),
      cip_pos: &CIPTable.lookup(tl.cip, Epoch.to_seconds(&1) + 69.184),
      cip_state: &CIPTable.lookup_rates(tl.cip, Epoch.to_seconds(&1) + 69.184),
      fixed_pos: &EarthOrientation.position_rotation(&1, p, tl.cip),
      fixed_state: &EarthOrientation.rotation(&1, p, tl.cip)
    ],
    do: measure.(name, epochs, 10, fun)

for {name, fun} <- [
      exact_pos: &EarthOrientation.position_rotation(&1, p, :exact),
      exact_state: &EarthOrientation.rotation(&1, p, :exact)
    ],
    do: measure.(name, Enum.take_every(epochs, 4), 1, fun)

for {name, fun} <- [
      cip_build: fn _ -> CIPTable.build(f, l) end,
      corr_build: fn _ -> Subdaily.prepare(s.subdaily, f, l, 1800) end,
      build: fn _ -> Timeline.prepare_table(pre, a, b) end
    ],
    do: measure.(name, [1], 4, fun)

# Account for ref-counted payloads as well as the on-heap table terms.
tables = {tl.cip, tl.corrections}

payload =
  for binary <- [tl.cip.samples, elem(tl.corrections, 2)], is_binary(binary), reduce: 0 do
    n -> n + byte_size(binary)
  end

IO.inspect(:erts_debug.size(tables) * :erlang.system_info(:wordsize) + payload,
  label: "table bytes"
)
