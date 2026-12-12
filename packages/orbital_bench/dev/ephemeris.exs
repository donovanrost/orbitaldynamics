# From orbital_astro: ERL_FLAGS="+S 1" mix run ../orbital_bench/dev/ephemeris.exs [kernel]
alias Orbital.Astro.Environment.{
  CachedEnvironment,
  Ephemeris,
  FixedEnvironment,
  SourceBoundProvider
}

alias Orbital.Foundation.{Epoch, Frame}

defmodule EphemerisTiming do
  def measure(name, repeats, f, units \\ 1) do
    f.()

    samples =
      for _ <- 1..7 do
        {us, _} =
          :timer.tc(fn ->
            for _ <- 1..repeats, reduce: nil do
              _ -> f.()
            end
          end)

        us / (units * repeats)
      end

    IO.puts("#{name} #{Float.round(Enum.at(Enum.sort(samples), 3), 4)} us")
  end

  def transfer(term) do
    owner = self()

    receiver =
      spawn(fn ->
        receive do
          {:value, _} -> send(owner, :received)
        end
      end)

    send(receiver, {:value, term})

    receive do
      :received -> :ok
    end
  end
end

alias EphemerisTiming, as: B
path = List.first(System.argv()) || "test/fixtures/ephemeris/de440s-excerpt.bsp"
B.measure("load", 1, fn -> Ephemeris.load(path) end)
{:ok, kernel} = Ephemeris.load(path)
t0 = 820_497_600

times =
  for step <- 0..15,
      c <- [0, 0.05, 0.08, 0.12, 0.28, 0.33, 0.25, 0.31, 0.65, 0.6, 0.86, 1, 1],
      do: t0 + step * 60 + c * 60

for target <- [:moon, :sun], axes <- [:icrf, :eci_j2000] do
  win = {Epoch.new!(t0), Epoch.new!(t0 + 86400)}
  {:ok, p} = Ephemeris.prepare(kernel, target, :earth, win, axes: axes)

  for {name, query} <- [position: &Ephemeris.position/2, state: &Ephemeris.state/2] do
    B.measure(
      "#{target} #{axes} #{name}",
      30,
      fn -> Enum.map(times, &query.(p, &1)) end,
      length(times)
    )
  end

  B.measure(
    "#{target} #{axes} batch states",
    30,
    fn -> Ephemeris.batch(p, times) end,
    length(times)
  )
end

for days <- [1, 30, 365] do
  win = {Epoch.new!(t0), Epoch.new!(t0 + days * 86400)}
  prep = fn -> Ephemeris.prepare(kernel, :sun, :earth, win) end
  B.measure("prepare Sun #{days}d", 10, prep)
  {:ok, p} = prep.()

  IO.puts(
    "Sun #{days}d external bytes #{:erlang.external_size(p)}, flat heap words #{:erts_debug.flat_size(p)}"
  )

  tuple_pieces =
    for {lo, hi, l, r, chain} <- p.pieces do
      segments =
        for {init, step, first, recs} <- chain do
          rows =
            for {mid, radius, pos, vel} <- Tuple.to_list(recs) do
              to_tuple = fn bin -> for(<<x::little-float <- bin>>, do: x) |> List.to_tuple() end
              {mid, radius, to_tuple.(pos), to_tuple.(vel)}
            end

          {init, step, first, List.to_tuple(rows)}
        end

      {lo, hi, l, r, segments}
    end

  B.measure("send binary handle #{days}d", 80, fn -> B.transfer(p) end)
  tuple_handle = %{p | pieces: tuple_pieces}
  B.measure("send tuple handle #{days}d", 80, fn -> B.transfer(tuple_handle) end)
end

e = Epoch.new!(t0, :utc)

B.measure("ad hoc Sun state including prepare", 10, fn ->
  {:ok, p} = Ephemeris.prepare(kernel, :sun, :earth, {e, e})
  Ephemeris.at(p, e)
end)

{:ok, dataset} = SourceBoundProvider.load(SourceBoundProvider.checked_in_options())
B.measure("cached environment sample", 500, fn -> CachedEnvironment.at(e, dataset) end)

fixed =
  FixedEnvironment.new!(Frame.earth_inertial_j2000(), e,
    starts_at_s: t0,
    ends_at_s: t0 + 86400,
    rotation_rate_rad_s: 0.0000729,
    rotation_angle_rad: 0.0,
    sun_direction: {1.0, 0.0, 0.0}
  )

B.measure("fixed environment sample", 500, fn -> FixedEnvironment.at(e, fixed) end)

B.measure("J2 acceleration only", 10000, fn ->
  Orbital.Astro.Propagators.J2.acceleration(
    {7000.0, 1200.0, 500.0},
    398_600.4418,
    6378.137,
    0.00108263
  )
end)
