defmodule Orbital.MissionAnalysis.Resource.PhaseTransfer do
  @moduledoc false
  alias Orbital.MissionAnalysis.Budget
  alias Orbital.MissionAnalysis.Resource.{Battery, Generation.SolarArray}
  alias SolarArray.Batch

  # Only a certified anchor sampler can prepare future midpoint states.
  # An integer input clip and integer bus efficiency can produce integer
  # watts, which cannot be reconstructed from the compact double alone.
  def prepare(
        %Battery.Session{
          storage: :energy,
          known_parameters: true,
          generation_module: SolarArray,
          generation_session: solar
        },
        true
      ) do
    if Batch.supported?(solar) and
         not (is_integer(solar.input_limit) and is_integer(solar.bus_efficiency)) and
         not match?(%{electrical: %{bound_peak: :unknown}}, solar),
       do: Batch.model(solar)
  end

  def prepare(_, _), do: nil

  def run(intervals, segment, session, model, cache, fetch, charge) do
    initial = {Battery.transfer(session, segment.start), cache}

    if model != nil and not match?(%{profile: %{law: _}, binding: {_, _, _, _}}, segment) do
      intervals
      |> Stream.chunk_every(512)
      |> Enum.reduce_while(initial, fn chunk, {_, ctx} = pair ->
        n = length(chunk)

        result =
          if n > 1 and Budget.replay_gate(n) == :enabled and
               ctx.resource.evaluations + n <= ctx.resource.policy.max_evaluations do
            batch(chunk, pair, session, model, fetch, charge)
          else
            scalar(chunk, pair, session, fetch, charge)
          end

        if elem(result, 0) == nil, do: {:halt, result}, else: {:cont, result}
      end)
    else
      scalar(intervals, initial, session, fetch, charge)
    end
  end

  # Profile.at leaves the threaded cache unchanged. Reserve enough room
  # for the chunk, then charge only the prefix consumed by the scalar fold.
  defp batch(intervals, {initial, cache}, session, model, fetch, charge) do
    {rows, stop} =
      Enum.reduce_while(intervals, {[], nil}, fn {_, a, b}, {rows, nil} ->
        case fetch.(a + (b - a) / 2, cache) do
          {:ok, sample, ^cache} ->
            case Batch.pack(sample, session.generation_session) do
              nil -> {:halt, {rows, :generation}}
              packed -> {:cont, {[{sample, a, b, packed} | rows], nil}}
            end

          {_, _, ^cache} ->
            {:halt, {rows, :input}}
        end
      end)

    case rows do
      [_, _ | _] ->
        rows = Enum.reverse(rows)
        data = for {_, _, _, bin} <- rows, into: <<>>, do: bin
        watts = Batch.run(model, data, 0, false)
        Budget.count_stage("solar_transfer_batches")

        {transfer, ctx, _} =
          Enum.reduce_while(rows, {initial, cache, watts}, fn
            {sample, a, b, _}, {acc, ctx, <<w::float-native, tail::binary>>} ->
              ctx = charge.(ctx)
              {:ok, next} = Battery.extend_watts(acc, sample, a, b, session, w)
              {:cont, {next, ctx, tail}}

            {sample, a, b, _}, {acc, ctx, <<>>} ->
              ctx = charge.(ctx)
              :unknown = Battery.extend_transfer(acc, sample, a, b, session)
              {:halt, {nil, ctx, <<>>}}
          end)

        cond do
          transfer == nil -> {nil, ctx}
          stop == :input -> {nil, ctx}
          stop == :generation -> {nil, charge.(ctx)}
          true -> {transfer, ctx}
        end

      _ ->
        scalar(intervals, {initial, cache}, session, fetch, charge)
    end
  end

  defp scalar(intervals, pair, session, fetch, charge) do
    Enum.reduce_while(intervals, pair, fn {_, a, b}, {transfer, ctx} ->
      case fetch.(a + (b - a) / 2, ctx) do
        {:ok, sample, ctx} ->
          ctx = charge.(ctx)

          case Battery.extend_transfer(transfer, sample, a, b, session) do
            {:ok, next} -> {:cont, {next, ctx}}
            :unknown -> {:halt, {nil, ctx}}
          end

        {_, _, ctx} ->
          {:halt, {nil, ctx}}
      end
    end)
  end
end
