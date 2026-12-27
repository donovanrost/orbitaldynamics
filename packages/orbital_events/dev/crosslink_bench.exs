Code.require_file("crosslink_support.exs", __DIR__)

defmodule CrosslinkBench do
  alias CrosslinkExample, as: E
  alias Orbital.Events.{EventSearch, EventSearch.Source, EventDetectors.Crosslink}
  alias Orbital.Events.Crosslink, as: C
  alias Orbital.Foundation.{Epoch, Frame, StateVector}

  def timed(label, fun) do
    :erlang.garbage_collect()
    {us, v} = :timer.tc(fun)
    IO.puts("#{label} #{us / 1.0e6} s")
    v
  end

  def year do
    sky = timed("year environment", fn -> E.sky(365) end)

    {a, b} =
      timed("year states", fn ->
        {E.track(E.orbit(0, 0), 365), E.track(E.orbit(1.2, 0.2), 365)}
      end)

    for columns <- [[], :all], k <- [1, System.schedulers_online()] do
      timed("year columns=#{inspect(columns)} workers=#{k}", fn ->
        result = C.scan(E.model(), a, b, sky, columns: columns, concurrency: k, acquisition_s: 5)
        {length(result.windows), Enum.sum(for {_, buf} <- result.columns, do: byte_size(buf))}
      end)
      |> IO.inspect()
    end
  end

  def day do
    sky = timed("day environment", fn -> E.sky(1) end)
    fleet = timed("day states", &E.fleet/0)
    pairs = for a <- Map.keys(fleet), b <- Map.keys(fleet), a < b, do: {a, b}

    for {links, model} <- [{E.neighbors(), E.model()}, {pairs, C.new!(height: 80, maximum: 6500)}],
        k <- [1, System.schedulers_online()] do
      run = fn {a, b} ->
        length(C.scan(model, fleet[a], fleet[b], sky, acquisition_s: 5).windows)
      end

      timed("day pairs=#{length(links)} workers=#{k}", fn ->
        if k == 1 do
          Enum.map(links, run)
        else
          Task.async_stream(links, run, max_concurrency: k, ordered: false)
          |> Enum.map(fn {:ok, x} -> x end)
        end
        |> Enum.sum()
      end)
      |> IO.inspect()
    end

    timed("day scalar", fn ->
      source = fn f ->
        frame = Frame.earth_inertial_j2000()

        Source.new!(
          fn t ->
            {_, x, y, z, u, v, w} = f.(t)
            {:ok, StateVector.new!({x, y, z}, {u, v, w}, Epoch.new!(t, :tdb), frame)}
          end,
          Epoch.new!(0, :tdb),
          Epoch.new!(86400, :tdb),
          frame,
          %{"evaluation" => "circular"}
        )
      end

      fun =
        Crosslink.usable("link", source.(E.orbit(1.2, 0.2)), E.model(), sky,
          value_tolerance: 1.0e-12
        )

      {:ok, r} =
        EventSearch.run(source.(E.orbit(0, 0)), [fun],
          starts_at: Epoch.new!(0, :tdb),
          ends_at: Epoch.new!(86400, :tdb),
          max_check_step_s: 10,
          time_tolerance_s: 1.0e-6,
          max_iterations: 64,
          max_evaluations: 100_000
        )

      {r["scan_epoch_count"], r["function_evaluation_count"], length(hd(r["results"])["events"])}
    end)
    |> IO.inspect()
  end
end

IO.inspect(System.schedulers_online(), label: "schedulers")
unless "day" in System.argv(), do: CrosslinkBench.year()
unless "year" in System.argv(), do: CrosslinkBench.day()
