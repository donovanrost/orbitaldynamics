defmodule Orbital.Astro.ReferenceData.SpaceWeather do
  @moduledoc "CelesTrak flux and geomagnetic indices, indexed by their published UTC date."
  @header ~w(DATE BSRN ND KP1 KP2 KP3 KP4 KP5 KP6 KP7 KP8 KP_SUM AP1 AP2 AP3 AP4 AP5 AP6 AP7 AP8 AP_AVG CP C9 ISN F10.7_OBS F10.7_ADJ F10.7_DATA_TYPE F10.7_OBS_CENTER81 F10.7_OBS_LAST81 F10.7_ADJ_CENTER81 F10.7_ADJ_LAST81)
  @csv Enum.join(@header, ",")
  @aps [
    0,
    2,
    3,
    4,
    5,
    6,
    7,
    9,
    12,
    15,
    18,
    22,
    27,
    32,
    39,
    48,
    56,
    67,
    80,
    94,
    111,
    132,
    154,
    179,
    207,
    236,
    300,
    400
  ]
  @flux %{
    "OBS" => "observed",
    "INT" => "interpolated",
    "PRD" => "predicted_daily",
    "PRM" => "predicted_monthly"
  }
  defstruct [:first_daily, :daily_count, :monthly, :columns, :retrieved_mjd]

  def parse(bytes, opts) do
    [header | lines] = bytes |> String.trim_trailing() |> :binary.split("\n", [:global])

    if String.trim_trailing(header, "\r") == @csv and lines != [] do
      retrieved =
        opts[:retrieved_at] && Date.diff(DateTime.to_date(opts[:retrieved_at]), ~D[1858-11-17])

      lines
      |> Enum.with_index(2)
      |> Enum.reduce_while({[], nil, nil}, fn {line, n}, {rows, prev, last_type} ->
        fields = :binary.split(String.trim_trailing(line, "\r"), ",", [:global])

        with 31 <- length(fields),
             [date | _] <- fields,
             {:ok, d} <- Date.from_iso8601(date),
             type when is_map_key(@flux, type) <- Enum.at(fields, 26),
             true <- consecutive?(prev, last_type, d, type),
             {:ok, values} <- values(fields, type) do
          {:cont, {[{d, values} | rows], d, type}}
        else
          _ -> {:halt, {:error, {:invalid_space_weather_row, n}}}
        end
      end)
      |> build(retrieved)
    else
      {:error, {:invalid_space_weather_header, 1}}
    end
  end

  defp consecutive?(nil, _, date, "PRM"), do: date.day == 1
  defp consecutive?(nil, _, _, _), do: true

  defp consecutive?(prev, _, d, "PRM") do
    next_month = prev |> Date.end_of_month() |> Date.add(1)
    d == next_month
  end

  defp consecutive?(prev, last, d, type),
    do: last != "PRM" and (last != "PRD" or type == "PRD") and Date.diff(d, prev) == 1

  defp values(fields, type) do
    fields
    |> Enum.with_index()
    |> Enum.reduce_while([], fn {s, i}, acc ->
      case field(String.trim(s), i, type) do
        :invalid -> {:halt, :invalid}
        v -> {:cont, [v | acc]}
      end
    end)
    |> case do
      :invalid -> :error
      reverse -> {:ok, reverse |> Enum.reverse() |> List.to_tuple()}
    end
  end

  defp field(s, i, _) when i in [0, 26], do: s
  defp field("", i, _) when i not in [24, 25], do: nil

  defp field(s, i, _) when i == 21 or i >= 24 do
    case Float.parse(s) do
      {v, ""} when (i == 21 and v >= 0 and v <= 2.5) or (i != 21 and v > 0) -> v
      _ -> :invalid
    end
  end

  defp field(s, i, type) do
    with {v, ""} when v >= 0 <- Integer.parse(s) do
      valid =
        cond do
          i == 2 -> v in 1..27
          i in 3..10 -> v <= 90 and (type in ["PRD", "PRM"] or rem(v, 10) in [0, 3, 7])
          i == 11 -> v <= 720
          i in 12..19 -> v <= 400 and (type in ["PRD", "PRM"] or v in @aps)
          i == 20 -> v <= 400
          i == 22 -> v <= 9
          true -> true
        end

      if valid, do: v, else: :invalid
    else
      _ -> :invalid
    end
  end

  defp build({:error, _} = err, _), do: err

  defp build({reverse, _, _}, retrieved) do
    rows = Enum.reverse(reverse)
    {daily, monthly} = Enum.split_while(rows, fn {_, r} -> elem(r, 26) != "PRM" end)
    cols = for i <- 0..30, do: List.to_tuple(Enum.map(rows, fn {_, r} -> elem(r, i) end))
    count = length(daily)

    table = %__MODULE__{
      first_daily: if(count > 0, do: elem(hd(daily), 0)),
      daily_count: count,
      columns: List.to_tuple(cols),
      monthly: monthly |> Enum.with_index(count) |> Map.new(fn {{d, _}, i} -> {d, i} end),
      retrieved_mjd: retrieved
    }

    groups =
      Map.new(["f10_7", "geomagnetic"], fn group ->
        runs =
          rows
          |> Enum.chunk_by(fn {d, r} ->
            {quality(group, r, mjd(d), retrieved), elem(r, 26) == "PRM"}
          end)
          |> Enum.flat_map(fn run ->
            {first, r} = hd(run)
            status = quality(group, r, mjd(first), retrieved)

            if elem(r, 26) == "PRM" do
              Enum.map(run, fn {d, _} -> segment(mjd(d), mjd(d), "node", "monthly", status) end)
            else
              [
                segment(
                  mjd(first),
                  mjd(elem(List.last(run), 0)) + 1,
                  "half_open",
                  "daily",
                  status
                )
              ]
            end
          end)

        {group, runs}
      end)

    gaps =
      case {List.last(daily), List.first(monthly)} do
        {{a, _}, {b, _}} ->
          if Date.diff(b, a) > 1,
            do: [segment(mjd(a) + 1, mjd(b), "half_open", "none", "unsampled")],
            else: []

        _ ->
          []
      end

    {:ok, table,
     %{
       "segments" => groups,
       "gaps" => gaps,
       "coverage" => coverage(daily, monthly),
       "units" => %{"kp" => "index × 10", "ap" => "2 nT", "flux" => "sfu"},
       "columns" => @header,
       "geomagnetic_forecast_basis" => if(retrieved, do: "caller-reported retrieved_at")
     }}
  end

  defp coverage(daily, monthly) do
    bins =
      case daily do
        [] ->
          []

        [{first, _} | _] ->
          [
            segment(
              mjd(first),
              mjd(elem(List.last(daily), 0)) + 1,
              "half_open",
              "daily",
              "sampled"
            )
          ]
      end

    bins ++
      Enum.map(monthly, fn {date, _} ->
        segment(mjd(date), mjd(date), "node", "monthly", "sampled")
      end)
  end

  defp segment(a, b, bounds, cadence, status),
    do: %{
      "first_mjd" => a,
      "last_mjd" => b,
      "bounds" => bounds,
      "cadence" => cadence,
      "status" => status
    }

  defp mjd(d), do: Date.diff(d, ~D[1858-11-17])
  defp quality("f10_7", r, _, _), do: Map.fetch!(@flux, elem(r, 26))

  defp quality("geomagnetic", r, day, retrieved) do
    cond do
      Enum.all?(3..20, &is_nil(elem(r, &1))) -> "absent"
      Enum.any?(3..20, &is_nil(elem(r, &1))) -> "partial"
      is_integer(retrieved) and day > retrieved -> "forecast"
      true -> "unclassified"
    end
  end

  def lookup(%__MODULE__{} = t, %Date{} = date) do
    offset = t.first_daily && Date.diff(date, t.first_daily)

    i =
      if is_integer(offset) and offset >= 0 and offset < t.daily_count,
        do: offset,
        else: t.monthly[date]

    if is_integer(i) do
      row = for c <- 0..30, do: elem(elem(t.columns, c), i)
      r = List.to_tuple(row)

      {:ok, Map.new(Enum.zip(@header, row)),
       Map.new(["f10_7", "geomagnetic"], &{&1, quality(&1, r, mjd(date), t.retrieved_mjd)})}
    else
      {:error, :no_sample}
    end
  end
end
