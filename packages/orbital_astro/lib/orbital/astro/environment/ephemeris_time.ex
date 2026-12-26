defmodule Orbital.Astro.Environment.EphemerisTime do
  @moduledoc "Time arguments for geometric position queries. Numeric inputs are seconds past J2000 on the named scale."
  alias Orbital.Foundation.{Epoch, LeapSeconds, TimeScale}

  def query_time(opts) do
    case Keyword.fetch(opts, :seconds_since_j2000) do
      {:ok, t} -> tdb(t, opts[:time_scale])
      :error -> tdb(opts[:tdb_seconds], :tdb)
    end
  end

  @default_model TimeScale.tdb_model_id(:circular_179)
  @doc "Returns the SPK query time and the model evidence if the TT/TDB edge was traversed."
  def query_time(opts, conversion) do
    case Keyword.fetch(opts, :seconds_since_j2000) do
      {:ok, t} -> query(t, Keyword.get(opts, :time_scale), conversion)
      :error -> query(Keyword.get(opts, :tdb_seconds), :tdb, conversion)
    end
  end

  defp query(t, :tdb, []) when is_number(t), do: {:ok, t, nil}

  defp query(t, scale, []) when scale in [:tt, :tai, :utc] do
    with value when is_number(value) <- tdb(t, scale), do: {:ok, value, @default_model}
  end

  defp query(t, scale, conversion) do
    if is_number(t) and scale in Epoch.scales() do
      with {:ok, value} <- Epoch.convert(Epoch.new!(t, scale), :tdb, conversion) do
        id = if scale not in [:tdb, :tcb], do: model_evidence(conversion)
        {:ok, Epoch.to_seconds(value), id}
      end
    else
      {:error, :invalid_ephemeris_epoch}
    end
  end

  defp model_evidence(options) do
    case Keyword.get(options, :tdb_model, :circular_179) do
      %module{} = model -> {TimeScale.tdb_model_id(model), module.tdb_source(model)}
      model -> TimeScale.tdb_model_id(model)
    end
  end

  @doc false
  def put_model(source, nil), do: Map.drop(source, ["tdb_model", "tdb_source"])

  def put_model(source, {id, detail}),
    do: Map.merge(source, %{"tdb_model" => id, "tdb_source" => detail})

  def put_model(source, id), do: source |> Map.delete("tdb_source") |> Map.put("tdb_model", id)

  def evidence(scales, conversion) do
    if Enum.any?(scales, &(&1 not in [:tdb, :tcb])) do
      put_model(%{}, model_evidence(conversion))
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
