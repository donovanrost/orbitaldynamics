defmodule Orbital.Estimation.Fit do
  @moduledoc false
  alias Orbital.Estimation.{GNSS, Measurement, Native, Result, Station}
  alias Orbital.Foundation.Matrix

  def prepare(p) do
    slots = Map.new(Enum.with_index(p.offsets))
    indices = Map.new(p.epochs, fn {t, offset} -> {t, Map.fetch!(slots, offset)} end)
    prior = if p.prior, do: {p.prior.mean, p.prior.lower, p.prior.rows}

    observations =
      Enum.map(p.obs, fn o ->
        m = o.measurement

        diagonal =
          case o.whitening do
            {:diagonal, d} -> d
            {:lower, _} -> nil
          end

        {o.lower, diagonal, p.thresholds[length(m.observed)], if(m.enabled, do: m.raw_transform),
         if(m.enabled, do: m.raw_lower)}
      end)

    prepared =
      Native.fit_problem(
        {p.scales, length(p.force_parameters), prior, observations, p.editing, limit(p.warmup),
         p.tolerance, limit(p.divergence_limit), limit(p.max_iterations)}
      )

    Map.merge(p, %{
      fit: prepared,
      slots: indices,
      reports: Enum.map(p.output_epochs, &Map.fetch!(indices, &1))
    })
  end

  # User limits are arbitrary positive integers. An unreachable limit must stay unreachable.
  defp limit(n), do: min(n, 18_446_744_073_709_551_615)

  def run(p, states, params, stm, x, updates, previous) do
    start = {p.fit, x, stm, p.reports, updates, previous}
    acc = %{start: start, pending: [], records: [], qr_us: 0}

    with {:ok, a} <- evaluate(p.obs, p, states, params, acc),
         {:ok, b} <- flush(a, p.profile, true) do
      {decision, next, increases, {cost, prior_cost, wrms, norm, accepted, edited, invalid},
       uncertainty} = b.start

      summary = %{
        cost: cost,
        prior_cost: prior_cost,
        wrms: wrms,
        normalized_correction: norm,
        accepted: accepted,
        edited: edited,
        invalid: invalid
      }

      records = Enum.reverse(b.records)
      indices = for r <- records, r.status == :accepted, do: r.index

      {:ok,
       %{
         records: records,
         summary: summary,
         previous: {indices, cost, norm, increases},
         decision: decision,
         next: next,
         uncertainty: uncertainty,
         qr_us: b.qr_us
       }}
    end
  end

  defp evaluate([], _, _, _, a), do: {:ok, a}

  defp evaluate([o | rest], p, states, params, a) do
    custom = o.measurement.enabled and o.model not in [GNSS, Station]
    # The prior and pending observations can still fail. Settle them before
    # invoking user code, without solving a partial arc or rotating its tail.
    with {:ok, a} <- if(custom, do: flush(a, p.profile, false), else: {:ok, a}) do
      case observation(o, p, states, params, custom) do
        {:ok, row, record} ->
          evaluate(rest, p, states, params, %{a | pending: [{row, record} | a.pending]})

        stop ->
          with {:ok, _} <- flush(a, p.profile, false) do
            case stop do
              {:raise, kind, reason, stack} -> :erlang.raise(kind, reason, stack)
              error -> error
            end
          end
      end
    end
  end

  defp observation(o, p, states, params, true),
    do: pack(o, p, o.model.evaluate(o.measurement, states, params))

  defp observation(o, p, states, params, false) do
    result =
      if o.measurement.enabled,
        do: o.model.evaluate(o.measurement, states, params),
        else: :disabled

    pack(o, p, result)
  catch
    kind, reason -> {:raise, kind, reason, __STACKTRACE__}
  end

  defp pack(o, _, :disabled), do: {:ok, :disabled, Result.record(o)}
  defp pack(o, _, {:invalid, reason}), do: {:ok, :invalid, %{Result.record(o) | reason: reason}}
  defp pack(o, _, {:error, reason}), do: {:error, {:measurement, o.index, reason}}

  defp pack(o, p, {:ok, e}) do
    m = o.measurement
    n = length(m.observed)

    with true <- Matrix.vector?(Map.get(e, :predicted), n),
         r = Measurement.difference(m, m.observed, e.predicted),
         true <- Matrix.vector?(r, n) do
      record = %{Result.record(o) | raw: if(is_nil(m.raw_transform), do: r)}
      {:ok, {r, design(o, e, p, n)}, record}
    else
      _ -> {:error, {:measurement, o.index, :invalid_prediction}}
    end
  end

  defp design(%{model: GNSS, measurement: %{epochs: [epoch]}}, _, %{mids: [], slots: slots}, _),
    do: Map.fetch!(slots, epoch)

  defp design(o, e, p, n) do
    blocks = Map.get(e, :state_partials)
    direct = Map.get(e, :parameter_partials, %{})
    # Bad partials are irrelevant if Rust edits this observation.
    with true <- is_list(blocks) and is_map(direct),
         true <-
           Enum.all?(direct, fn {k, v} ->
             Map.has_key?(o.measurement.parameters, k) and Matrix.vector?(v, n)
           end),
         true <-
           Enum.all?(blocks, fn
             {t, h} -> Map.has_key?(p.slots, t) and Matrix.shape?(h, n, 6)
             _ -> false
           end) do
      {Enum.map(blocks, fn {t, h} -> {Map.fetch!(p.slots, t), h} end),
       Enum.map(p.mids, fn k -> Map.get_lazy(direct, k, fn -> Matrix.zeros(n) end) end)}
    else
      _ -> :invalid
    end
  end

  defp flush(a, profile, finish) do
    {rows, records} = a.pending |> Enum.reverse() |> Enum.unzip()
    call = fn -> Native.fit_chunk(a.start, rows, finish) end
    {us, result} = if profile, do: :timer.tc(call), else: {0, call.()}

    case result do
      {:ok, diagnostics, start} ->
        done =
          Enum.zip_reduce(records, diagnostics, a.records, fn rec, d, acc ->
            [record(rec, d) | acc]
          end)

        {:ok, %{a | start: start, qr_us: a.qr_us + us, records: done, pending: []}}

      :arithmetic ->
        raise ArithmeticError

      :malformed ->
        raise ArgumentError, "invalid prepared fit"

      {:invalid_partials, i} ->
        {:error, {:measurement, i, :invalid_partials}}

      :rank_deficient ->
        {:error, :rank_deficient}
    end
  end

  defp record(rec, status) when is_atom(status), do: Map.put(rec, :status, status)

  defp record(rec, {status, d, raw, w}) do
    Map.put(%{rec | raw: rec.raw || raw, whitened: w, mahalanobis_squared: d}, :status, status)
  end
end
