defmodule Orbital.Astro.ReferenceData.MsisWeather do
  @moduledoc """
  Prepared NRLMSISE-00 weather inputs. Times are UTC calendar seconds from J2000.
  Daily slots retain observed (Earth-distance) F10.7 and the seven Ap inputs.
  Monthly forecasts interpolate between nodes only when both values are present.
  """

  alias Orbital.Astro.ReferenceData.{Ingested, SpaceWeather}
  alias Orbital.Foundation.Arguments
  @day 86_400
  @slot 10_800
  @csv_version "cssi.utc_calendar.v1"
  defstruct [:origin, :slots, :nodes, :table, :cutover, :constant, :identity]

  def constant(previous, centered, ap) do
    indices = if is_tuple(ap), do: Tuple.to_list(ap), else: [ap]

    if Enum.all?([previous, centered], &(Arguments.finite_number?(&1) and &1 > 0)) and
         ((is_tuple(ap) and length(indices) == 7) or is_number(ap)) and
         Enum.all?(indices, &(Arguments.finite_number?(&1) and &1 >= 0 and &1 <= 400)) do
      f107 = previous * 1.0
      f107a = centered * 1.0
      values = Enum.map(indices, fn value -> if value == 0, do: 0.0, else: value * 1.0 end)

      {model_ap, evidence_ap} =
        case values do
          [daily] -> {daily, daily}
          storm -> {List.to_tuple(storm), storm}
        end

      {:ok,
       %__MODULE__{
         constant: {f107, f107a, model_ap},
         identity: %{
           convention: "nrlmsise00.constant_indices.v1",
           kind: :constant_indices,
           f107: f107,
           f107a: f107a,
           ap: evidence_ap
         }
       }}
    else
      {:error, :invalid_constant_space_weather}
    end
  end

  def prepare(%Ingested{value: %SpaceWeather{} = table, dataset: dataset, report: report}) do
    nodes = table.monthly |> Enum.map(fn {date, i} -> {utc(date), i} end) |> Enum.sort()
    origin = if table.first_daily, do: utc(table.first_daily), else: elem(hd(nodes), 0)
    cutover = origin + (table.daily_count - 1) * @day
    p = %__MODULE__{origin: origin, table: table, nodes: List.to_tuple(nodes), cutover: cutover}
    count = if nodes == [], do: table.daily_count * 8, else: max(0, (table.daily_count - 1) * 8)
    slots = for i <- 0..(count - 1)//1, do: derive(p, origin + i * @slot)
    slots = List.to_tuple(slots)

    digest =
      :crypto.hash(:sha256, :erlang.term_to_binary({slots, nodes, dataset.sha256}))
      |> Base.encode16(case: :lower)

    {:ok,
     %{
       p
       | slots: slots,
         identity: %{
           convention: @csv_version,
           file_sha256: dataset.sha256,
           table_sha256: digest,
           source: dataset.source,
           retrieved_mjd: table.retrieved_mjd,
           coverage: report["coverage"]
         }
     }}
  end

  defp utc(date), do: Date.diff(date, ~D[2000-01-01]) * @day - 43200

  def lookup(%__MODULE__{constant: value}, _) when not is_nil(value), do: {:ok, value}

  def lookup(%__MODULE__{} = p, t) when is_number(t) do
    i = Integer.floor_div(floor(t) - p.origin, @slot)

    cond do
      i < 0 -> {:error, {:outside_space_weather_coverage, t}}
      i < tuple_size(p.slots) -> elem(p.slots, i)
      true -> derive(p, t)
    end
  end

  @doc "Inputs used by the model, selecting daily Ap for predicted rows."
  def model_inputs(%{constant: value}, _) when not is_nil(value), do: {:ok, value}

  def model_inputs(p, t) do
    if storm?(p, t) do
      lookup(p, t)
    else
      with {:ok, f} <- value(p, t - @day, 24),
           {:ok, c} <- value(p, t, 27),
           {:ok, ap} <- value(p, t, 20),
           do: {:ok, {f, c, ap}}
    end
  end

  defp storm?(p, t) do
    i = Integer.floor_div(floor(t) - p.origin, @day)
    i >= 0 and i < p.table.daily_count and column(p, 26, i) in ["OBS", "INT"]
  end

  @doc "Input-quality exposure in seconds of requested model time. Categories can overlap across inputs."
  def exposure(%{constant: c}, a, b) when not is_nil(c), do: %{constant_indices: abs(b - a)}
  def exposure(p, a, b) when a > b, do: exposure(p, b, a)

  def exposure(p, a, b) do
    first = Integer.floor_div(floor(a) - p.origin, @slot)
    last = Integer.floor_div(floor(b) - p.origin, @slot)
    # Bound iteration even for requests far outside the supplied dataset.
    size =
      if tuple_size(p.nodes) == 0,
        do: p.table.daily_count * 8,
        else: floor((elem(elem(p.nodes, tuple_size(p.nodes) - 1), 0) - p.origin) / @slot) + 1

    outside = max(0, min(b, p.origin) - a) + max(0, b - max(a, p.origin + size * @slot))
    init = if outside > 0 or last < 0 or first >= size, do: %{missing: outside}, else: %{}

    init = Enum.reduce(Enum.uniq(classify(p, a) ++ classify(p, b)), init, &Map.put_new(&2, &1, 0))

    Enum.reduce(max(0, first)..min(last, size - 1)//1, init, fn slot, acc ->
      lo = max(a, p.origin + slot * @slot)
      hi = min(b, p.origin + (slot + 1) * @slot)
      # A monthly interpolation begins immediately after its first node.
      flags = classify(p, if(hi > lo, do: (hi + lo) / 2, else: lo))
      Enum.reduce(flags, acc, fn key, m -> Map.update(m, key, hi - lo, &(&1 + hi - lo)) end)
    end)
  end

  defp classify(p, t) do
    case model_inputs(p, t) do
      {:error, _} ->
        [:missing]

      {:ok, _} ->
        flux = quality(p, t, :flux) ++ quality(p, t - @day, :flux)
        lags = if storm?(p, t), do: 0..19, else: [0]
        Enum.uniq(flux ++ Enum.flat_map(lags, &quality(p, t - &1 * @slot, :ap)))
    end
  end

  defp quality(p, t, group) do
    i = Integer.floor_div(floor(t) - p.origin, @day)

    if i < 0 or i >= p.table.daily_count or (tuple_size(p.nodes) > 0 and t > p.cutover) do
      [:predicted_monthly]
    else
      case {column(p, 26, i), group} do
        {"PRD", _} ->
          [:predicted_daily]

        {"INT", :flux} ->
          [:interpolated]

        {_, :flux} ->
          [:observed]

        {_, :ap} ->
          mjd = 51_544 + Integer.floor_div(p.origin + 43200, @day) + i

          if p.table.retrieved_mjd && mjd < p.table.retrieved_mjd,
            do: [:observed],
            else: [:unclassified]
      end
    end
  end

  def validate_span(%__MODULE__{constant: c}, _, _) when not is_nil(c), do: :ok
  def validate_span(p, a, b) when a > b, do: validate_span(p, b, a)

  def validate_span(p, a, b) do
    with {:ok, _} <- model_inputs(p, a), {:ok, _} <- model_inputs(p, b) do
      first = Integer.floor_div(floor(a) - p.origin, @slot) + 1
      last = Integer.floor_div(floor(b) - p.origin, @slot)

      Enum.reduce_while(first..last//1, :ok, fn i, :ok ->
        case model_inputs(p, p.origin + i * @slot) do
          {:ok, _} -> {:cont, :ok}
          error -> {:halt, error}
        end
      end)
    end
  end

  defp derive(p, t) do
    with {:ok, f} <- value(p, t - @day, 24),
         {:ok, c} <- value(p, t, 27),
         {:ok, d} <- value(p, t, 20),
         {:ok, a} <- ap(p, t),
         {:ok, b} <- ap(p, t - @slot),
         {:ok, e} <- ap(p, t - 2 * @slot),
         {:ok, g} <- ap(p, t - 3 * @slot),
         {:ok, h} <- mean(p, t - 4 * @slot),
         {:ok, j} <- mean(p, t - 12 * @slot) do
      {:ok, {f, c, {d, a, b, e, g, h, j}}}
    end
  end

  defp mean(%{cutover: cutoff, nodes: nodes} = p, t) when t > cutoff and tuple_size(nodes) > 0,
    do: value(p, t, 20)

  defp mean(p, t) do
    Enum.reduce_while(0..7, {:ok, 0}, fn lag, {:ok, sum} ->
      case ap(p, t - lag * @slot) do
        {:ok, v} -> {:cont, {:ok, sum + v / 8}}
        error -> {:halt, error}
      end
    end)
  end

  defp ap(p, t) do
    i = Integer.floor_div(floor(t) - p.origin, @day)

    if i >= 0 and i < p.table.daily_count and column(p, 26, i) in ["OBS", "INT"] do
      slot = Integer.mod(Integer.floor_div(floor(t) - p.origin, @slot), 8)
      required(column(p, 12 + slot, i), 12 + slot, t)
    else
      value(p, t, 20)
    end
  end

  defp value(p, t, col) do
    i = Integer.floor_div(floor(t) - p.origin, @day)

    cond do
      i >= 0 and i < p.table.daily_count and (tuple_size(p.nodes) == 0 or t <= p.cutover) ->
        required(column(p, col, i), col, t)

      tuple_size(p.nodes) > 0 and t >= p.origin ->
        interpolate(p, t, col)

      true ->
        {:error, {:outside_space_weather_coverage, t}}
    end
  end

  defp interpolate(p, t, col) do
    index = lower_bound(p.nodes, t, 0, tuple_size(p.nodes))

    if index == tuple_size(p.nodes) do
      {:error, {:outside_space_weather_coverage, t}}
    else
      {right, j} = elem(p.nodes, index)

      cond do
        right == t ->
          required(column(p, col, j), col, t)

        index == 0 and p.table.daily_count == 0 ->
          {:error, {:outside_space_weather_coverage, t}}

        true ->
          {left, i} =
            if index == 0,
              do: {p.cutover, p.table.daily_count - 1},
              else: elem(p.nodes, index - 1)

          with {:ok, a} <- required(column(p, col, i), col, left),
               {:ok, b} <- required(column(p, col, j), col, right),
               do: {:ok, a + (b - a) * ((t - left) / (right - left))}
      end
    end
  end

  defp lower_bound(_, _, i, i), do: i

  defp lower_bound(nodes, t, lo, hi) do
    mid = div(lo + hi, 2)

    if elem(elem(nodes, mid), 0) < t,
      do: lower_bound(nodes, t, mid + 1, hi),
      else: lower_bound(nodes, t, lo, mid)
  end

  defp column(p, c, i), do: elem(elem(p.table.columns, c), i)

  defp required(nil, col, t) do
    name =
      case col do
        24 -> :f107_observed
        27 -> :f107_observed_center81
        20 -> :ap_daily
        _ -> {:ap_3h, col - 12}
      end

    {:error, {:missing_space_weather_column, name, t}}
  end

  defp required(v, _, _), do: {:ok, v}
end
