defmodule Orbital.MissionAnalysis.Resource.Timeline.Native do
  @moduledoc false
  @on_load :load
  def load do
    :erlang.load_nif(
      :filename.join(:code.priv_dir(:orbital_mission_analysis), ~c"timeline_v1"),
      0
    )
  end

  def batch(_, _, _, _), do: :erlang.nif_error(:not_loaded)
  def batch_dirty(_, _, _, _), do: :erlang.nif_error(:not_loaded)
end

defmodule Orbital.MissionAnalysis.Resource.Timeline do
  @moduledoc false
  alias Orbital.MissionAnalysis.Budget
  alias Orbital.MissionAnalysis.Resource.Timeline.Native

  @row_bytes 23 * 8
  @minimum 8

  def eligible?(_, true, _, _) do
    Budget.count_stage("recorder_steady")
    false
  end

  def eligible?(session, false, duration, step)
      when duration < @minimum * step and length(session.edges) < @minimum do
    Budget.count_stage("recorder_short_level")
    false
  end

  def eligible?(_, false, _, _) do
    loaded = Code.ensure_loaded?(Native)
    unless loaded, do: Budget.count_stage("recorder_unavailable")
    loaded
  end

  # Speculate on pure numeric rows only. The original runner still decides
  # whether a row can be consumed and charges each callback in order.
  def reduce(intervals, session, pair, advance) do
    contacts =
      for c <- Tuple.to_list(session.contacts),
          into: <<>>,
          do: <<c.start::float-native, c.stop::float-native, c.offer::float-native>>

    intervals
    |> Stream.chunk_every(128)
    |> Enum.reduce_while(pair, fn chunk, {acc, _} = pair ->
      case prepare(chunk, session, contacts, acc.state) do
        {:ok, rows} ->
          Budget.count_stage("recorder_native_prepared", length(chunk))
          consume(chunk, rows, pair, advance)

        reason ->
          Budget.count_stage(reason, length(chunk))
          consume(chunk, nil, pair, advance)
      end
    end)
  end

  defp consume([], _, pair, _), do: {:cont, pair}

  defp consume([interval | rest], rows, pair, advance) do
    {interval, tail} =
      case rows do
        nil ->
          {interval, nil}

        <<row::binary-size(@row_bytes), tail::binary>> ->
          {s, a, b} = interval
          {{Map.put(s, :recorder_row, row), a, b}, tail}
      end

    case advance.(interval, pair) do
      {:cont, next} -> consume(rest, tail, next, advance)
      halt -> halt
    end
  end

  defp prepare(chunk, _, _, _) when length(chunk) < @minimum, do: "recorder_small"

  defp prepare(chunk, s, contacts, state) do
    with {:ok, spans} <- pack(chunk, s.phase) do
      config = {s.capacity, s.reserve, s.write, s.read}

      delivery =
        if Map.has_key?(state, "delivered_bit"),
          do: {state["delivered_bit"], state["preempted_downlink_bit"]}

      initial =
        {state["stored_bit"], state["generated_bit"], state["written_bit"],
         state["downlinked_bit"], state["lost_bit"], state["unused_downlink_bit"], delivery}

      result =
        if tuple_size(s.contacts) > 128,
          do: Native.batch_dirty(config, initial, spans, contacts),
          else: Native.batch(config, initial, spans, contacts)

      {:ok, result}
    else
      :invalid -> "recorder_inputs"
    end
  rescue
    ArgumentError -> "recorder_partition"
  end

  defp pack(chunk, phase) do
    Enum.reduce_while(chunk, {:ok, <<>>}, fn
      {%{mode: %{"parameters" => p}, phase: name}, a, b}, {:ok, bin} when is_map(p) ->
        g = p["data_rate_bit_s"]
        tx = Map.get(p, "downlink_rate_cap_bit_s", 0)
        required = Map.get(p, "delivery_rate_bit_s", 0)
        extra = Map.get(phase, name, 0)

        if is_number(g) and is_number(tx) and is_number(required) do
          {:cont,
           {:ok,
            <<bin::binary, a::float-native, b::float-native, g::float-native, extra::float-native,
              tx::float-native, required::float-native>>}}
        else
          {:halt, :invalid}
        end

      _, _ ->
        {:halt, :invalid}
    end)
  end
end
