defmodule Orbital.Foundation.UtcHistory do
  @moduledoc false
  @external_resource Path.expand("../../../priv/tai-utc.dat", __DIR__)
  @sha "3524e1ae34d67e858873a89e59983bbc5bd100221da898e796c1b36036a310c3"
  @bytes File.read!(@external_resource)
  unless Orbital.Artifact.Encoding.sha256_hex(@bytes) == @sha,
    do: raise("unexpected USNO UTC history")

  @unit 1_000_000_000_000_000
  @nano 1_000_000_000
  # Midnight UTC count, midnight TAI−UTC in ns, drift in ns per UTC second.
  @rows (for line <- String.split(@bytes, "\n", trim: true) do
           [_, jd, a, ref, b] =
             Regex.run(
               ~r/JD (\d+)\.5\s+TAI-UTC=\s+([\d.]+)\s+S \+ \(MJD - (\d+)\.\) X ([\d.]+)\s*S/,
               line
             )

           ns = fn s ->
             [i, f] = String.split(s, ".")
             String.to_integer(i <> String.pad_trailing(f, 9, "0"))
           end

           mjd = String.to_integer(jd) - 2_400_000
           daily = ns.(b)
           0 = rem(daily, 86400)

           {(mjd - 51544) * 86400 - 43200, ns.(a) + (mjd - String.to_integer(ref)) * daily,
            div(daily, 86400)}
         end)
  @modern for {u, n, 0} <- @rows, do: {u, div(n, @nano)}
  # Explanatory Supplement §2.58.1 (1992), 5 ms step into 1961.
  @start (36934 - 51544) * 86400 - 43200
  @history [{@start, 1_417_818_000 - 366 * 1_296_000, 15} | @rows]
  @segments (for [{u, n, r}, {v, m, _}] when r > 0 <- Enum.chunk_every(@history, 2, 1, :discard) do
               {u, n, r, v, v * @unit + m * 1_000_000}
             end)
            |> Enum.reverse()
  def modern, do: @modern
  def sha256, do: @sha
  def start, do: @start

  def segment(s), do: find(s, @segments)
  defp find(s, [{u, _, _, _, _} = row | _]) when s >= u, do: row
  defp find(s, [_ | rest]), do: find(s, rest)
  defp find(_, []), do: {:error, :utc_before_table}

  def forward(s, fs, leap) do
    with {u, n, r, v, limit} <- segment(if(leap, do: s - 1, else: s)) do
      ns = n + (s - u) * r
      t = s * @unit + fs + ns * 1_000_000 + div(fs * r + 500_000_000, @nano)

      cond do
        leap and (s != v or t >= limit) -> {:error, :invalid_leap_second}
        t >= limit -> {:error, :nonexistent_utc}
        true -> {:ok, Integer.floor_div(t, @unit), Integer.mod(t, @unit)}
      end
    end
  end

  def inverse(s, fs), do: invert(s * @unit + fs, @segments)
  defp invert(_, []), do: {:error, :utc_before_table}

  defp invert(t, [{u, n, r, v, limit} | rest]) do
    origin = u * @unit + n * 1_000_000

    if t < origin do
      invert(t, rest)
    else
      # Round the inverse affine map once. A skipped TAI tick just before
      # midnight must stay on this side of the segment boundary.
      elapsed = div((t - origin) * @nano + div(@nano + r, 2), @nano + r)
      image = origin + elapsed + div(elapsed * r + 500_000_000, @nano)
      x = if image >= limit, do: elapsed - 1, else: elapsed
      count = u + div(x, @unit)
      {:ok, count, rem(x, @unit), count == v}
    end
  end

  defp split(s) do
    i = floor(s)

    case round((s - i) * @unit) do
      @unit -> {i + 1, 0}
      fs -> {i, fs}
    end
  end

  def offset(s) do
    {i, fs} = split(s)
    with {:ok, t, f} <- forward(i, fs, false), do: t - i + (f - fs) / @unit
  end

  def count(t) do
    {i, fs} = split(t)

    case inverse(i, fs) do
      {:ok, s, f, false} -> s + f / @unit
      {:ok, _, _, true} -> {:error, :unrepresentable_utc_leap_second}
      error -> error
    end
  end
end
