defmodule Orbital.Astro.Environment.EphemerisTime do
  @moduledoc "Time arguments for geometric position queries. Numeric inputs are seconds past J2000 on the named scale."
  alias Orbital.Foundation.{Epoch, LeapSeconds, TimeScale}

  def query_time(opts) do
    case Keyword.fetch(opts, :seconds_since_j2000) do
      {:ok, t} -> tdb(t, opts[:time_scale])
      :error -> tdb(opts[:tdb_seconds], :tdb)
    end
  end

  @doc "Returns the SPK query time and evidence for the TT/TDB edge, if traversed."
  def query_time(opts, conversion) do
    {t, scale} =
      case Keyword.fetch(opts, :seconds_since_j2000) do
        {:ok, t} -> {t, opts[:time_scale]}
        :error -> {opts[:tdb_seconds], :tdb}
      end

    cond do
      not is_number(t) or scale not in Epoch.scales() ->
        {:error, :invalid_ephemeris_epoch}

      conversion == [] and scale in [:tdb, :tt, :tai, :utc] ->
        with value when is_number(value) <- tdb(t, scale),
             do: {:ok, value, evidence([scale], conversion)}

      true ->
        with {:ok, value} <- Epoch.convert(Epoch.new!(t, scale), :tdb, conversion),
             do: {:ok, Epoch.to_seconds(value), evidence([scale], conversion)}
    end
  end

  def evidence(scales, conversion) do
    if Enum.any?(scales, &(&1 not in [:tdb, :tcb])) do
      model = Keyword.get(conversion, :tdb_model, :circular_179)
      %{"tdb_model" => TimeScale.tdb_model_id(model)}
    else
      %{}
    end
  end

  def tdb(t, :utc, h) when is_number(t) and not is_nil(h) do
    with tai when is_number(tai) <- TimeScale.utc_to_tai(t, h), do: tdb(tai, :tai)
  end

  def tdb(t, scale, _), do: tdb(t, scale)

  def tdb(t, :tdb) when is_number(t), do: t
  def tdb(t, :tt) when is_number(t), do: TimeScale.tt_to_tdb(t)
  def tdb(t, :tai) when is_number(t), do: t |> TimeScale.tai_to_tt() |> TimeScale.tt_to_tdb()

  def tdb(t, :utc) when is_number(t) do
    with tai when is_number(tai) <- TimeScale.utc_to_tai(t), do: tdb(tai, :tai)
  end

  def tdb(_, _), do: {:error, :invalid_ephemeris_epoch}

  def continuous_span(scale, lo, hi, h \\ nil)

  def continuous_span(:utc, lo, hi, h) do
    with a when is_number(a) <- LeapSeconds.tai_minus_utc(lo, h),
         b when is_number(b) <- LeapSeconds.tai_minus_utc(hi, h) do
      if LeapSeconds.transition?(min(lo, hi), max(lo, hi), h),
        do: {:error, :utc_span_crosses_leap_second},
        else: :ok
    end
  end

  def continuous_span(_, _, _, _), do: :ok

  @doc false
  def next_float(value), do: -previous_float(-value)

  @doc false
  def previous_float(value) when value == 0, do: -5.0e-324

  def previous_float(value) do
    <<bits::64>> = <<value::float>>
    <<prev::float>> = <<bits + if(value > 0, do: -1, else: 1)::64>>
    prev
  end
end
