# Invoked by navigation_step.exs host, from orbital_estimation.
defmodule NavigationHost do
  alias Orbital.Astro.Propagators.Numerical
  alias Orbital.Estimation.Problem
  alias Orbital.Foundation.{Epoch, Matrix}
  @exe "../../target/release/orbital_estimation_navigation"
  @minute 60_000_000_000
  @methods [rk4: [integrator: {Numerical.RK4, max_step_s: 30}], dop: []]

  def run do
    {_, 0} =
      System.cmd("cargo", ~w(build --release --locked --offline -p orbital_estimation_navigation),
        cd: "../.."
      )

    truth = File.stream!("test/fixtures/full_force_pv.csv") |> Enum.map(&NavigationStudy.parse/1)
    inputs = for i <- 33..96, do: NavigationStudy.fixes(truth, i)

    scores =
      for start <- [20, 40], gap <- [1, 5] do
        stop = start + gap

        cases =
          for {initial, obs} <- inputs do
            warm = Enum.take(obs, start)
            full = warm ++ Enum.slice(obs, stop - 1, 4)
            [{initial, warm, stop}, {initial, full, stop + 3}]
          end

        traces = replay(List.flatten(cases), 0) |> Enum.chunk_every(2)

        rows =
          for {{pair, [coast, full]}, i} <- Enum.with_index(Enum.zip(cases, traces), 33) do
            for {method, opts} <- @methods,
                {kind, job, trace} <- [{:coast, hd(pair), coast}, {:full, List.last(pair), full}] do
              compare(job, trace, method, opts, {start, gap, i, kind})
            end

            score(start, stop, coast, full, Enum.at(truth, stop))
          end

        counts =
          for k <- [:established, :covered, :accepted, :recovered], do: Enum.count(rows, & &1[k])

        rms = for k <- [:r, :v], do: norm(Enum.map(rows, & &1[k])) / 8

        maxima =
          for k <- [:branch, :coast, :recovery, :nis], do: Enum.max(Enum.map(rows, & &1[k]))

        IO.inspect({start * 60, gap * 60, counts, rms, maxima},
          label: "cell, counts, RMS, max branch/coast/recovery m and return NIS",
          charlists: :as_lists
        )

        Enum.min(counts) >= 61 and hd(rms) <= 50 and List.last(rms) <= 0.3
      end

    for {m, _} <- @methods,
        do: IO.inspect(Process.get(m), label: Atom.to_string(m), limit: :infinity)

    true = Enum.all?(scores) and Enum.all?(@methods, fn {m, _} -> Process.get(m).pass end)
  end

  defp tag(e) do
    %{seconds: s, femtoseconds: 0} = Epoch.convert!(e, :gps)
    s * 1_000_000_000
  end

  defp floats(xs), do: for(x <- List.flatten(xs), into: <<>>, do: <<x::float-little>>)

  defp pack({initial, obs, n}, mode) do
    t = tag(initial.epoch)
    fixes = Map.new(obs, &{tag(&1.epoch), &1})

    l =
      for i <- 0..5, j <- 0..i, do: if(i == j, do: if(i < 3, do: 0.005, else: 0.00005), else: 0.0)

    ticks =
      for k <- 1..n do
        time = t + k * @minute

        case fixes[time] do
          nil ->
            <<time::signed-little-64, 0>>

          f ->
            [
              <<time::signed-little-64, 1, time::signed-little-64>>,
              floats([f.value, f.covariance])
            ]
        end
      end

    [
      <<n::little-32, mode, t::signed-little-64, t::signed-little-64>>,
      floats([Problem.state_vector(initial), l]),
      ticks
    ]
  end

  defp replay(jobs, mode) do
    file =
      Path.join(
        System.tmp_dir!(),
        "navigation-#{System.pid()}-#{System.unique_integer([:positive])}"
      )

    File.write!(file, Enum.map(jobs, &pack(&1, mode)), [:exclusive])

    try do
      {bytes, 0} = System.cmd("sh", ["-c", ~S(exec "$1" < "$2"), "sh", @exe, file])

      {arcs, <<>>} =
        Enum.map_reduce(jobs, bytes, fn {initial, _, n}, data ->
          Enum.map_reduce(1..n, data, fn i, bin ->
            <<status, nis::binary-size(8), 1, t::signed-little-64, _::binary-size(20),
              values::binary-size(216), rest::binary>> = bin

            true = t == tag(initial.epoch) + i * @minute
            {x, l} = Enum.split(for(<<v::float-little <- values>>, do: v), 6)
            {rows, []} = Enum.map_reduce(1..6, l, &Enum.split(&2, &1))

            score =
              case nis do
                <<v::float-little>> -> v
                _ -> nil
              end

            {%{
               x: x,
               l: rows,
               status: Map.fetch!(%{2 => :accepted, 3 => :missing, 9 => :edited}, status),
               nis: score
             }, rest}
          end)
        end)

      arcs
    after
      File.rm!(file)
    end
  end

  defp ground({initial, obs, n}, opts) do
    r = NavigationStudy.filter(initial, obs, 1.0e-11, n, opts)
    fixes = Map.new(r.residuals, &{&1.epoch, &1})
    ^n = length(tl(r.nodes))

    for node <- tl(r.nodes) do
      f = fixes[node.epoch]

      %{
        x: node.filtered,
        l: node.covariance_factor,
        status: if(f, do: f.status, else: :missing),
        nis: f && f.mahalanobis_squared
      }
    end
  end

  defp compare(job, trace, m, opts, id) do
    ref = ground(job, opts)
    {margin, limit} = if m == :rk4, do: {1.0e-9, 1.0e-6}, else: {0.01, 0.05}

    summary =
      Process.get(m, %{
        margin: 1.0,
        ties: [],
        edits: 0,
        split: nil,
        bit: nil,
        info: nil,
        violation: nil,
        max: [0.0, 0.0],
        pass: true
      })

    pairs = Enum.zip(trace, ref)

    decisions =
      Enum.with_index(pairs, 1)
      |> Enum.reduce(summary, fn {{a, b}, k}, s ->
        d = if b.nis, do: abs(b.nis / 20.06 - 1), else: 1.0
        split = a.status != b.status
        where = {id, k, a.status, b.status, a.nis, b.nis}

        %{
          s
          | margin: min(s.margin, d),
            ties: if(d <= margin, do: [where | s.ties], else: s.ties),
            edits: s.edits + if(a.status == :edited, do: 1, else: 0),
            split: s.split || if(split, do: where),
            pass: s.pass and (not split or d <= margin)
        }
      end)

    if m == :rk4 and id == {20, 1, 33, :full} do
      [{%{status: :accepted} = a, %{status: :accepted} = b} | rest] = pairs
      {left, right} = intersection(job, [{%{a | status: :edited}, b} | rest], opts)
      :missing = hd(left).status
      :missing = hd(right).status
      %{pass: true, max: errors} = continuous(left, right, summary, limit, id)
      IO.inspect(errors, label: "forced RK4 check after dropping first fix")
    end

    {trace, ref} =
      if Enum.any?(pairs, fn {a, b} -> a.status != b.status end) do
        intersection(job, pairs, opts)
      else
        {trace, ref}
      end

    Process.put(m, continuous(trace, ref, decisions, limit, id))
  end

  defp intersection({initial, obs, n}, pairs, opts) do
    kept =
      Enum.filter(obs, fn f ->
        {a, b} = Enum.at(pairs, div(tag(f.epoch) - tag(initial.epoch), @minute) - 1)
        a.status == :accepted and b.status == :accepted
      end)

    forced = {initial, kept, n}
    {hd(replay([forced], 1)), ground(forced, [editing: false] ++ opts)}
  end

  defp continuous(trace, ref, decisions, limit, id) do
    Enum.zip(trace, ref)
    |> Enum.with_index(1)
    |> Enum.reduce(decisions, fn {{a, b}, k}, s ->
      sig = Enum.map(b.l, &norm/1)
      x = Enum.zip_with([a.x, b.x, sig], fn [u, v, w] -> abs(u - v) / w end) |> Enum.max()

      l =
        Enum.zip_with([a.l, b.l, sig], fn [u, v, w] ->
          Matrix.sub(u, v) |> Enum.map(&abs/1) |> Enum.max() |> Kernel./(w)
        end)
        |> Enum.max()

      err = max(x, l)
      where = {id, k, x, l}

      %{
        s
        | max: Enum.zip_with(s.max, [x, l], &max/2),
          bit: s.bit || if(floats([a.x, a.l]) != floats([b.x, b.l]), do: where),
          info: s.info || if(err > 1.0e-9, do: where),
          violation: s.violation || if(err > limit, do: where),
          pass: s.pass and err <= limit
      }
    end)
  end

  defp norm(x), do: :math.sqrt(Matrix.dot(x, x))
  defp sigma(a), do: 1000 * norm(List.flatten(Enum.take(a.l, 3)))

  defp score(start, stop, coast, full, truth) do
    p = List.last(coast)
    error = Matrix.sub(p.x, Problem.state_vector(truth))
    {r, v} = Enum.split(error, 3)
    branch = Enum.at(full, start - 1)
    ok = branch.status == :accepted
    first = Enum.at(full, stop - 1)
    final = sigma(List.last(full))

    %{
      established: ok,
      covered: ok and Enum.all?(Enum.zip(error, p.l), fn {e, l} -> abs(e) <= 3 * norm(l) end),
      accepted: ok and first.status == :accepted,
      recovered: ok and final <= 10,
      r: 1000 * norm(r),
      v: 1000 * norm(v),
      branch: sigma(branch),
      coast: sigma(p),
      recovery: final,
      nis: first.nis
    }
  end
end

{us, _} = :timer.tc(&NavigationHost.run/0)
IO.inspect(us / 1.0e6, label: "seconds")
