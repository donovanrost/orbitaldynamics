# Run with ERL_FLAGS='+S 1:1' mix run dev/close_benchmark.exs
alias Orbital.Conjunction.CloseApproach, as: C
times = Enum.to_list(0..86400//60)
m = length(times)

orbit = fn phase ->
  for t <- times do
    a = t * 0.0011 + phase
    c = :math.cos(a)
    s = :math.sin(a)
    {{6900 * c, 6900 * s, 0.0}, {-7.59 * s, 7.59 * c, 0.0}}
  end
end

track = fn states ->
  Enum.zip_with(states, tl(states), &C.segment(&1, &2, 60)) |> List.to_tuple()
end

pack = fn states ->
  for {{x, y, z}, {u, v, w}} <- states,
      into: <<>>,
      do:
        <<x::little-float-64, y::little-float-64, z::little-float-64, u::little-float-64,
          v::little-float-64, w::little-float-64>>
end

nominal = track.(orbit.(0))
post = track.(orbit.(0.0002))
far = pack.(orbit.(1))
near = pack.(orbit.(0.00021))

for n <- [100, 1000, 10000] do
  {prep, {:ok, c}} =
    :timer.tc(fn ->
      states = near <> :binary.copy(far, n - 1)

      C.prepare(
        %{
          states: states,
          status: :binary.copy(<<0>>, n * m),
          ids: Enum.map(1..n, &to_string/1),
          shape: {n, m, 6},
          radius_km: 1
        },
        times
      )
    end)

  {cull, s} = :timer.tc(fn -> C.cull(c, nominal, [post]) end)
  {refine, r} = :timer.tc(fn -> C.screen(c, post, s) end)

  IO.inspect(
    {n, prep, cull, refine, length(s.intervals), length(r.hits),
     byte_size(c.states) + byte_size(c.status), :erlang.memory(:total)}
  )
end
