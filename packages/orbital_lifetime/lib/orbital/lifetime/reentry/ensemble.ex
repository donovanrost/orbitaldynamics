defmodule Orbital.Lifetime.Reentry.Ensemble do
  @moduledoc false
  alias Orbital.Foundation.{Arguments, Matrix}
  alias Orbital.Lifetime.Reentry.{Flight, Footprint}

  @keys ~w(samples seed drag_log_sigma time_log_sigma state_covariance weather_weights heuristic_fraction)

  def prepare(u, contexts, workers) do
    unless is_map(u) and Map.keys(u) -- @keys == [],
      do: raise(ArgumentError, "unexpected uncertainty input")

    n = Map.get(u, "samples", 200)
    seed = Map.get(u, "seed", 1)

    unless is_integer(seed) and seed in 0..2_147_483_647 and is_integer(n) and n in 2..10000 and
             is_integer(workers) and workers in 1..256,
           do: raise(ArgumentError, "invalid seed, samples or max_concurrency")

    factor =
      if Map.has_key?(u, "state_covariance") do
        case Matrix.psd_factor(u["state_covariance"], 6) do
          {:ok, l} -> l
          _ -> raise ArgumentError, "invalid state_covariance"
        end
      end

    weights =
      if Map.has_key?(u, "weather_weights") do
        w = u["weather_weights"]

        unless is_map(w) and map_size(w) > 0 and
                 Enum.all?(w, fn {k, x} ->
                   Map.has_key?(contexts, k) and Arguments.finite_number?(x) and x >= 0
                 end) and Enum.sum(Map.values(w)) > 0,
               do: raise(ArgumentError, "invalid weather_weights")

        total = Enum.sum(Map.values(w))

        Enum.sort(w)
        |> Enum.filter(fn {_, x} -> x > 0 end)
        |> Enum.map(fn {k, x} -> {k, x / total} end)
      end

    %{
      n: n,
      seed: seed,
      workers: workers,
      factor: factor,
      weights: weights,
      drag: Arguments.number!(Map.get(u, "drag_log_sigma", 0), "drag_log_sigma", 0, 1),
      time: Arguments.number!(Map.get(u, "time_log_sigma", 0), "time_log_sigma", 0, 1),
      fraction:
        Arguments.number!(Map.get(u, "heuristic_fraction", 0.2), "heuristic_fraction", 0, 1)
    }
  end

  def run(%{drag: d, time: m, factor: nil, weights: nil}, _, _, _) when d == 0 and m == 0, do: nil

  def run(u, contexts, initial, cases) do
    # Draw before dispatch. Ordered results and an explicit RNG state make the
    # first N/2 trials identical to a separate half-sized ensemble.
    {inputs, _} =
      Enum.map_reduce(1..u.n, :rand.seed_s(:exsss, u.seed), fn _, rng ->
        {w, rng} = :rand.uniform_s(rng)
        {[d, m | z], rng} = Enum.map_reduce(1..8, rng, fn _, s -> :rand.normal_s(s) end)
        {{choose(u.weights, w), d, m, z}, rng}
      end)

    f = fn {name, d, m, z} ->
      try do
        c = contexts[name]

        {r, state} =
          if u.drag == 0 and is_nil(u.factor) do
            cases[name]
          else
            s = if u.factor, do: perturb(initial, c.epoch, Matrix.mv(u.factor, z)), else: initial
            Flight.run(c, s, c.b * :math.exp(u.drag * d))
          end

        %{
          "case" => name,
          "physical_epoch_s" => r["reentry_epoch_s"],
          "point" => r["point"],
          "plane_latitude_deg" => if(state, do: Footprint.plane(state).latitude),
          "adjusted_epoch_s" =>
            if(r["remaining_s"], do: c.epoch + r["remaining_s"] * :math.exp(u.time * m))
        }
      rescue
        e in ArgumentError -> {:invalid, Exception.message(e)}
      end
    end

    draws =
      if u.workers == 1 or (u.drag == 0 and is_nil(u.factor)) do
        Enum.map(inputs, f)
      else
        Task.async_stream(inputs, f, max_concurrency: u.workers, timeout: :infinity)
        |> Enum.map(fn {:ok, x} -> x end)
      end

    Enum.each(draws, fn
      {:invalid, why} -> raise ArgumentError, "invalid ensemble realization: #{why}"
      _ -> :ok
    end)

    censored = Enum.count(draws, &is_nil(&1["adjusted_epoch_s"]))

    %{
      "count" => u.n,
      "seed" => u.seed,
      "rng" => "exsss",
      "draws" => draws,
      "censored" => censored,
      "percentiles" =>
        if(censored == 0, do: percentiles(Enum.map(draws, & &1["adjusted_epoch_s"])))
    }
  end

  defp choose(nil, _), do: "nominal"
  defp choose([{name, p} | rest], x) when x <= p or rest == [], do: name
  defp choose([{_, p} | rest], x), do: choose(rest, x - p)

  defp perturb({_, state, _}, epoch, delta) do
    x = Tuple.to_list(state.position_km) ++ Tuple.to_list(state.velocity_km_s)
    {r, v} = Enum.zip_with(x, delta, &+/2) |> Enum.split(3)
    Flight.initial(%{"position_km" => r, "velocity_km_s" => v}, epoch)
  end

  def sensitivities(u, c, initial, cases) do
    {nominal, _} = cases["nominal"]
    t = nominal["remaining_s"]

    weather =
      for {name, {r, _}} <- Enum.sort(cases), name != "nominal" do
        %{"source" => "weather", "parameter" => name, "shift_s" => shift(r, t)}
      end

    drag =
      if u.drag > 0 do
        [
          pair("drag", "log_sigma", fn sign ->
            shift(elem(Flight.run(c, initial, c.b * :math.exp(sign * u.drag)), 0), t)
          end)
        ]
      else
        []
      end

    time =
      if u.time > 0,
        do: [
          pair("time", "log_sigma", fn sign -> if t, do: t * (:math.exp(sign * u.time) - 1) end)
        ],
        else: []

    state =
      for {col, j} <- Enum.with_index(if(u.factor, do: Matrix.transpose(u.factor), else: []), 1),
          Enum.any?(col, &(&1 != 0)) do
        pair("state", "factor_column_#{j}", fn sign ->
          perturbed = perturb(initial, c.epoch, Enum.map(col, &(&1 * sign)))
          shift(elem(Flight.run(c, perturbed, c.b), 0), t)
        end)
      end

    weather ++ drag ++ time ++ state
  end

  defp shift(row, t), do: if(t && row["remaining_s"], do: row["remaining_s"] - t)

  defp pair(source, param, f),
    do: %{"source" => source, "parameter" => param, "minus_s" => f.(-1), "plus_s" => f.(1)}

  def percentiles(values) do
    n = length(values)
    sorted = List.to_tuple(Enum.sort(values))
    half = Enum.sort(Enum.take(values, div(n, 2)))

    Map.new([{"p05", 0.05}, {"p50", 0.5}, {"p95", 0.95}], fn {name, p} ->
      x = elem(sorted, ceil(n * p) - 1)
      {lo, hi} = ranks(n, p)

      {name,
       %{
         "epoch_s" => x,
         "interval_95_epoch_s" => [
           if(lo > 0, do: elem(sorted, lo - 1)),
           if(hi <= n, do: elem(sorted, hi - 1))
         ],
         "full_minus_half_s" => x - Enum.at(half, ceil(div(n, 2) * p) - 1)
       }}
    end)
  end

  # For K ~ Binomial(n,p), choose L,U with P(K<L), P(K>=U) <= .025.
  # Accumulate log masses by recurrence to avoid underflow at large n.
  defp ranks(n, p) do
    odds = :math.log(p / (1 - p))

    {lo, hi, _, _} =
      Enum.reduce_while(0..n, {0, n + 1, 0.0, n * :math.log(1 - p)}, fn k,
                                                                        {lo, hi, cdf, log_mass} ->
        cdf = cdf + :math.exp(log_mass)

        if cdf >= 0.975 or k == n do
          {:halt, {lo, k + 1, cdf, log_mass}}
        else
          {:cont,
           {if(cdf <= 0.025, do: k + 1, else: lo), hi, cdf,
            log_mass + odds + :math.log((n - k) / (k + 1))}}
        end
      end)

    {lo, hi}
  end
end
