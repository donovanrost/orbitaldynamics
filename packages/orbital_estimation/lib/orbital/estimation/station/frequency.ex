defmodule Orbital.Estimation.Station.Frequency do
  @moduledoc """
  Piecewise-linear transmitted carrier, prepared once for a pass.
  Frequencies and rates are separate ordered lists of {epoch, Hz} and
  {epoch, Hz/s}. A rate persists until the next rate declaration.
  """
  alias Orbital.Foundation.Epoch
  @enforce_keys [:knots, :stop, :digest]
  defstruct @enforce_keys

  def new(frequencies, rates \\ [], opts \\ []) do
    time = opts[:time_options] || []

    with {:ok, fs} <- stream(frequencies, time, :frequency),
         {:ok, rs} <- stream(rates, time, :rate),
         {:ok, stop} <- stop(opts[:stop], time),
         {:ok, knots} <- merge(fs, rs, nil, []) do
      if rs == [] and length(fs) == 1 and is_nil(stop),
        do: {:ok, elem(hd(fs), 1)},
        else: seal(knots, stop)
    end
  end

  defp stop(nil, _), do: {:ok, nil}
  defp stop(t, opts), do: Epoch.convert(t, :tai, opts)

  defp stream(rows, opts, kind) do
    Enum.reduce_while(rows, {:ok, []}, fn
      {t, v}, {:ok, acc} when is_number(v) and (kind == :rate or v > 0) ->
        with {:ok, t} <- Epoch.convert(t, :tai, opts),
             true <- acc == [] or Epoch.compare(t, elem(hd(acc), 0)) == :gt do
          {:cont, {:ok, [{t, v} | acc]}}
        else
          _ -> {:halt, {:error, :invalid_frequency_knots}}
        end

      _, _ ->
        {:halt, {:error, :invalid_frequency_knots}}
    end)
    |> case do
      {:ok, rev} -> {:ok, Enum.reverse(rev)}
      err -> err
    end
  end

  defp merge([], [], nil, _), do: {:error, :carrier_frequency_required}
  defp merge([], [], _, acc), do: {:ok, acc}

  defp merge(fs, rs, prev, acc) do
    order =
      cond do
        fs == [] -> :gt
        rs == [] -> :lt
        true -> Epoch.compare(elem(hd(fs), 0), elem(hd(rs), 0))
      end

    t = elem(hd(if order == :gt, do: rs, else: fs), 0)
    {f, r} = if prev, do: at(prev, t), else: {nil, 0}

    cond do
      is_nil(f) and order == :gt ->
        {:error, :rate_before_frequency}

      is_number(f) and f <= 0 ->
        {:error, :nonpositive_carrier}

      true ->
        {f, fs} = if order == :gt, do: {f, fs}, else: {elem(hd(fs), 1), tl(fs)}
        {r, rs} = if order == :lt, do: {r, rs}, else: {elem(hd(rs), 1), tl(rs)}
        knot = {t, f, r}
        merge(fs, rs, knot, [knot | acc])
    end
  end

  defp seal([{t, _, _} = last | _] = rev, stop) do
    if stop && (Epoch.compare(stop, t) == :lt or elem(at(last, stop), 0) <= 0) do
      {:error, :invalid_frequency_end}
    else
      knots = rev |> Enum.reverse() |> List.to_tuple()

      digest =
        :crypto.hash(:sha256, :erlang.term_to_binary({knots, stop}))
        |> Base.encode16(case: :lower)

      {:ok, %__MODULE__{knots: knots, stop: stop, digest: digest}}
    end
  end

  defp at({epoch, f, r}, t), do: {f + r * Epoch.diff(t, epoch), r}
  defp search(_, _, a, b) when b - a == 1, do: a

  defp search(k, t, a, b) do
    m = div(a + b, 2)

    if Epoch.compare(elem(elem(k, m), 0), t) == :gt,
      do: search(k, t, a, m),
      else: search(k, t, m, b)
  end

  @doc false
  def sample(f, _, _) when is_number(f), do: {:ok, f, 0, 0}

  def sample(%{knots: k, stop: stop}, epoch, offset) do
    t = Epoch.add(epoch, offset)

    if Epoch.compare(t, elem(elem(k, 0), 0)) == :lt or
         (stop != nil and Epoch.compare(t, stop) == :gt) do
      {:invalid, :outside_frequency_profile}
    else
      i = search(k, t, 0, tuple_size(k))
      {f, r} = at(elem(k, i), t)
      if f > 0, do: {:ok, f, r, i}, else: {:invalid, :nonpositive_carrier}
    end
  end

  # Integrate each interval locally, preserving sub-microsecond endpoint offsets.
  @doc false
  def integral(profile, {s, a}, {e, b}, dt) do
    with {:ok, f, r, i} <- sample(profile, s, a),
         {:ok, g, _, j} <- sample(profile, e, b) do
      duration = dt + (b - a)

      cond do
        duration <= 0 ->
          {:invalid, :invalid_transmit_window}

        i == j ->
          {:ok, duration * (f + 0.5 * r * duration), f, g}

        true ->
          cycles = integrate(profile.knots, i, j, Epoch.add(s, a), Epoch.add(e, b), f, r, 0.0)
          {:ok, cycles, f, g}
      end
    end
  end

  defp integrate(_, i, i, t, e, f, r, sum) do
    d = Epoch.diff(e, t)
    sum + d * (f + 0.5 * r * d)
  end

  defp integrate(k, i, j, t, e, f, r, sum) do
    {next, x, y} = elem(k, i + 1)
    d = Epoch.diff(next, t)
    integrate(k, i + 1, j, next, e, x, y, sum + d * (f + 0.5 * r * d))
  end
end
