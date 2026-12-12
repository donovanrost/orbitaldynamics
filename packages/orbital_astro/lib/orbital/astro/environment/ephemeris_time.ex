defmodule Orbital.Astro.Environment.EphemerisTime do
  @moduledoc "Time arguments for geometric position queries. Numeric inputs are seconds past J2000 on the named scale."
  alias Orbital.Foundation.{LeapSeconds, TimeScale}

  def query_time(opts) do
    case Keyword.fetch(opts, :seconds_since_j2000) do
      {:ok, t} -> tdb(t, opts[:time_scale])
      :error -> tdb(opts[:tdb_seconds], :tdb)
    end
  end

  def tdb(t, :tdb) when is_number(t), do: t
  def tdb(t, :tai) when is_number(t), do: t |> TimeScale.tai_to_tt() |> TimeScale.tt_to_tdb()

  def tdb(t, :utc) when is_number(t) do
    with tai when is_number(tai) <- TimeScale.utc_to_tai(t), do: tdb(tai, :tai)
  end

  def tdb(_, _), do: {:error, :invalid_ephemeris_epoch}

  def continuous_span(:utc, lo, hi) do
    with a when is_integer(a) <- LeapSeconds.tai_minus_utc(lo),
         b when is_integer(b) <- LeapSeconds.tai_minus_utc(hi) do
      if a == b, do: :ok, else: {:error, :utc_span_crosses_leap_second}
    end
  end

  def continuous_span(_, _, _), do: :ok
end
