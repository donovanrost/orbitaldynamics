defmodule Orbital.Link.Antenna.Table do
  @moduledoc """
  Regular absolute total-gain tables. Load UTF-8 numeric CSV bytes with
  `theta_deg,gain_dbi` or `theta_deg,phi_deg,gain_dbi` headers. Replace
  `gain_dbi` with `realized_gain_dbi` when impedance mismatch is included.
  Theta includes both poles. Phi starts at zero and wraps at 360 degrees.
  A repeated seam must be complete and identical. Row order is immaterial.

  Interpolation is linear in dB along each axis. A deep null between samples
  cannot be recovered. Supply finite measured values, including the measurement
  floor. Limits are 8 MiB, 250,000 data rows and 128 bytes per numeric row.
  The SHA-256 identifies the original file including whitespace and line endings.
  """
  alias Orbital.Artifact.Encoding
  defstruct [:values, :rows, :columns, :peak_dbi, :quantity, :sha256]

  @doc "Prepare a table once, returning {:ok, table} or {:error, reason}."
  def from_csv(bytes) when is_binary(bytes) and byte_size(bytes) <= 8_388_608 do
    with true <- String.valid?(bytes),
         [header, body] <- :binary.split(bytes, "\n"),
         {:ok, grid?, quantity} <- header(String.trim_trailing(header, "\r")),
         {:ok, cells} <- rows(body, grid?, %{}, 0),
         {:ok, table} <- prepare(cells, grid?) do
      {:ok, %{table | quantity: quantity, sha256: Encoding.sha256_hex(bytes)}}
    else
      {:error, _} = error -> error
      _ -> {:error, :invalid_csv}
    end
  end

  def from_csv(_), do: {:error, :invalid_size}

  for {label, quantity} <- [{"gain_dbi", :gain_dbi}, {"realized_gain_dbi", :realized_gain_dbi}] do
    defp header(unquote("theta_deg," <> label)), do: {:ok, false, unquote(quantity)}
    defp header(unquote("theta_deg,phi_deg," <> label)), do: {:ok, true, unquote(quantity)}
  end

  defp header(_), do: {:error, :unsupported_header}

  defp rows("", _, cells, _), do: {:ok, cells}
  defp rows(_, _, _, count) when count >= 250_000, do: {:error, :row_limit}

  defp rows(body, grid?, cells, count) do
    {line, rest} =
      case :binary.split(body, "\n") do
        [line, rest] -> {line, rest}
        [line] -> {line, ""}
      end

    with true <- byte_size(line) <= 128,
         {:ok, t, p, g} <-
           parse_row(:binary.split(String.trim_trailing(line, "\r"), ",", [:global]), grid?),
         true <- t >= 0 and t <= 180 and p >= 0 and p <= 360 do
      case Map.fetch(cells, {t, p}) do
        {:ok, other} when other != g -> {:error, {:conflicting_cell, count + 2}}
        _ -> rows(rest, grid?, Map.put(cells, {t, p}, g), count + 1)
      end
    else
      _ -> {:error, {:invalid_row, count + 2}}
    end
  end

  defp parse_row([t, g], false), do: parse_row([t, "0", g], true)

  defp parse_row([t, p, g], true) do
    with {t, ""} <- Float.parse(t),
         {p, ""} <- Float.parse(p),
         {g, ""} <- Float.parse(g),
         do: {:ok, t + 0.0, p + 0.0, g}
  end

  defp parse_row(_, _), do: :error

  defp prepare(cells, grid?) do
    {theta, phi} = Map.keys(cells) |> Enum.unzip()
    ts = Enum.sort(Enum.uniq(theta))
    ps = Enum.sort(Enum.uniq(phi))
    wrapped = List.last(ps) == 360
    unique_ps = if wrapped, do: List.delete_at(ps, -1), else: ps
    nr = length(ts)
    nc = length(unique_ps)

    cond do
      nr < 2 or hd(ts) != 0 or List.last(ts) != 180 or not regular?(ts, 180 / (nr - 1)) ->
        {:error, :theta_axis}

      nc == 0 or hd(unique_ps) != 0 or (grid? and nc < 2) or not regular?(unique_ps, 360 / nc) ->
        {:error, :phi_axis}

      map_size(cells) != nr * length(ps) ->
        {:error, :missing_cells}

      wrapped and Enum.any?(ts, &(cells[{&1, 0.0}] != cells[{&1, 360.0}])) ->
        {:error, :seam_mismatch}

      Enum.any?([0.0, 180.0], fn t ->
        Enum.any?(unique_ps, &(cells[{t, &1}] != cells[{t, 0.0}]))
      end) ->
        {:error, :pole_mismatch}

      true ->
        values = for t <- ts, p <- unique_ps, do: Map.fetch!(cells, {t, p})

        {:ok,
         %__MODULE__{
           values: List.to_tuple(values),
           peak_dbi: Enum.max(values),
           rows: nr,
           columns: nc
         }}
    end
  end

  defp regular?(axis, step),
    do: axis |> Enum.with_index() |> Enum.all?(fn {v, i} -> abs(v - i * step) <= 1.0e-10 end)

  @doc false
  def sample(%__MODULE__{rows: n, columns: m, values: data}, theta, phi) do
    row = theta * (n - 1) / 180
    i = min(trunc(row), n - 2)

    if m == 1 do
      lerp(elem(data, i), elem(data, i + 1), row - i)
    else
      wrapped = :math.fmod(phi, 360.0)
      col = if(wrapped < 0, do: wrapped + 360, else: wrapped) * m / 360
      j = rem(trunc(col), m)
      k = rem(j + 1, m)
      f = col - trunc(col)
      lo = lerp(elem(data, i * m + j), elem(data, i * m + k), f)
      hi = lerp(elem(data, (i + 1) * m + j), elem(data, (i + 1) * m + k), f)
      lerp(lo, hi, row - i)
    end
  end

  defp lerp(a, _, f) when f == 0, do: a
  defp lerp(_, b, f) when f == 1, do: b
  defp lerp(a, b, f), do: min(max((1 - f) * a + f * b, min(a, b)), max(a, b))
end
