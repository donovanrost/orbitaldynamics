# From orbital_bench: MIX_ENV=test mix run ../orbital_conjunction/dev/benchmark.exs
alias Orbital.Foundation.{Epoch, Frame, StateVector}
alias Orbital.Conjunction
fixture = Path.expand("../test/fixtures/cara", __DIR__)

messages =
  Path.join(fixture, "messages.json.gz") |> File.read!() |> :zlib.gunzip() |> JSON.decode!()

cases =
  for row <- Path.join(fixture, "cdms.json") |> File.read!() |> JSON.decode!() do
    {:ok, msg} = Orbital.Ccsds.Cdm.decode(messages[row["id"]], profile: :producer)
    {msg, row["radius_km"]}
  end

rows = Path.join(fixture, "alfano.json") |> File.read!() |> JSON.decode!()

kernel = fn i ->
  row = Enum.at(rows, i)

  objects =
    for k <- ["primary", "secondary"] do
      m = row[k]

      {StateVector.new!(
         List.to_tuple(m["position"]),
         List.to_tuple(m["velocity"]),
         Epoch.new!(0),
         Frame.gcrf()
       ), {:inertial, m["covariance"]}}
    end

  [{p, cp}, {s, cs}] = objects
  fn -> {:ok, _} = Conjunction.assess(p, cp, s, cs, row["radius_km"]) end
end

regular_row = Path.join(fixture, "omitron.json") |> File.read!() |> JSON.decode!() |> hd()

[p, s] =
  for key <- ["primary", "secondary"] do
    m = regular_row[key]

    {StateVector.new!(
       List.to_tuple(m["position"]),
       List.to_tuple(m["velocity"]),
       Epoch.new!(0),
       Frame.gcrf()
     ), {:inertial, m["covariance"]}}
  end

{primary, cp} = p
{secondary, cs} = s
regular = fn -> {:ok, _} = Conjunction.assess(primary, cp, secondary, cs, 0.020) end
needle = kernel.(3)
{msg, r} = hd(cases)
adapter = fn -> {:ok, _} = Conjunction.Cdm.assess(msg, radius_km: r) end

for {name, f} <- [
      {"regular kernel", regular},
      {"needle kernel", needle},
      {"decoded CDM", adapter}
    ] do
  for _ <- 1..200, do: f.()

  ns =
    for _ <- 1..5000 do
      t = System.monotonic_time(:nanosecond)
      f.()
      System.monotonic_time(:nanosecond) - t
    end
    |> Enum.sort()

  IO.puts("#{name} median #{Enum.at(ns, 2499) / 1000} µs, p99 #{Enum.at(ns, 4949) / 1000} µs")
end

work =
  List.to_tuple(
    Enum.map(cases, fn {msg, r} ->
      fn -> {:ok, _} = Conjunction.Cdm.assess(msg, radius_km: r) end
    end) ++ [needle]
  )

{us, :ok} =
  :timer.tc(fn -> Enum.each(0..99_999, fn i -> elem(work, rem(i, tuple_size(work))).() end) end)

IO.puts("100000 mixed encounters, #{us / 1.0e6} s, #{round(1.0e11 / us)} encounters/s")
