defmodule Orbital.Foundation.LeapSecondTable do
  @moduledoc "An immutable table of published UTC offset transitions and its declared expiry."
  defstruct [:rows, :expires_on, :bulletin, :updated_at]

  @months ~w(January February March April May June July August September October November December)
  @ntp ~D[1900-01-01]
  @first ~D[1972-01-01]

  def parse(bytes, format)
      when is_binary(bytes) and format in [:leap_second_dat, :leap_seconds_list] do
    lines = bytes |> String.trim_trailing() |> String.split("\n") |> Enum.with_index(1)

    with {:ok, state} <-
           Enum.reduce_while(lines, {:ok, %{rows: [], digits: []}}, fn {line, n}, {:ok, acc} ->
             case line(String.trim(line), format, acc) do
               {:ok, next} -> {:cont, {:ok, next}}
               _ -> {:halt, {:error, {:invalid_leap_record, n}}}
             end
           end),
         :ok <- integrity(state, format),
         [{last, _} | _] <- state.rows,
         %Date{} = expiry <- state[:expiry],
         true <- Date.after?(expiry, last) do
      rows =
        Enum.map(state.rows, fn {d, v} -> {Date.diff(d, ~D[2000-01-01]) * 86400 - 43200, v} end)

      {:ok,
       %__MODULE__{
         rows: Enum.reverse(rows),
         expires_on: expiry,
         bulletin: state[:bulletin],
         updated_at: state[:updated_at]
       }}
    else
      {:error, _} = e -> e
      _ -> {:error, :invalid_leap_table}
    end
  end

  def tai_minus_utc(%__MODULE__{rows: rows}, utc) when is_number(utc) do
    Enum.reduce_while(rows, {:error, :utc_before_table}, fn {t, v}, prev ->
      cond do
        t <= utc -> {:cont, v}
        is_integer(prev) and v < prev and utc >= t - 1 -> {:halt, {:error, :nonexistent_utc}}
        true -> {:halt, prev}
      end
    end)
  end

  defp line("", _, _), do: :error

  defp line("#$" <> s, :leap_seconds_list, a) do
    with {n, ""} <- Integer.parse(String.trim(s)),
         {:ok, dt} <- DateTime.from_unix(n - 2_208_988_800) do
      put(digits(a, s), :updated_at, dt)
    end
  end

  defp line("#@" <> s, :leap_seconds_list, a) do
    with {:ok, d} <- ntp(String.trim(s)), do: put(digits(a, s), :expiry, d)
  end

  defp line("#h" <> s, :leap_seconds_list, a) do
    words = String.split(s)

    if length(words) == 5 and Enum.all?(words, &Regex.match?(~r/\A[0-9a-fA-F]{1,8}\z/, &1)) do
      put(a, :hash, Enum.map_join(words, &String.pad_leading(String.downcase(&1), 8, "0")))
    end
  end

  defp line("#" <> s, :leap_second_dat, a) do
    case String.split(s) do
      ["Updated", "through", "IERS", "Bulletin", v | _] ->
        with {n, ""} <- Integer.parse(v), do: put(a, :bulletin, n)

      ["File", "expires", "on", d, m, y] ->
        with i when is_integer(i) <- Enum.find_index(@months, &(&1 == m)),
             {year, ""} <- Integer.parse(y),
             {day, ""} <- Integer.parse(d),
             {:ok, date} <- Date.new(year, i + 1, day),
             do: put(a, :expiry, date)

      _ ->
        {:ok, a}
    end
  end

  defp line("#" <> _, _, a), do: {:ok, a}

  defp line(s, :leap_seconds_list, a) do
    data = hd(:binary.split(s, "#"))
    with [t, v] <- String.split(data), {:ok, d} <- ntp(t), do: row(digits(a, data), d, v)
  end

  defp line(s, :leap_second_dat, a) do
    with [mjd, d, m, y, v] <- String.split(s),
         {day, ""} <- Integer.parse(d),
         {month, ""} <- Integer.parse(m),
         {year, ""} <- Integer.parse(y),
         {:ok, date} <- Date.new(year, month, day),
         {n, ""} <- Float.parse(mjd),
         true <- n == Date.diff(date, ~D[1858-11-17]),
         do: row(a, date, v)
  end

  defp row(a, %Date{day: 1} = date, v) do
    with {offset, ""} <- Integer.parse(v),
         true <-
           (case a.rows do
              [] -> date == @first and offset == 10
              [{prev, last} | _] -> Date.after?(date, prev) and abs(offset - last) == 1
            end) do
      {:ok, %{a | rows: [{date, offset} | a.rows]}}
    end
  end

  defp row(_, _, _), do: :error

  defp ntp(s) do
    with {n, ""} when n >= 0 and n < 250_000_000_000 and rem(n, 86400) == 0 <- Integer.parse(s),
         do: {:ok, Date.add(@ntp, div(n, 86400))}
  end

  defp put(a, k, v), do: if(Map.has_key?(a, k), do: :error, else: {:ok, Map.put(a, k, v)})
  defp digits(a, s), do: %{a | digits: [String.replace(s, ~r/\D/, "") | a.digits]}

  defp integrity(%{hash: h, digits: ds, updated_at: _}, :leap_seconds_list) do
    if Base.encode16(:crypto.hash(:sha, Enum.reverse(ds)), case: :lower) == h,
      do: :ok,
      else: {:error, :invalid_leap_hash}
  end

  defp integrity(%{bulletin: _}, :leap_second_dat), do: :ok
  defp integrity(_, _), do: {:error, :missing_leap_metadata}
end
