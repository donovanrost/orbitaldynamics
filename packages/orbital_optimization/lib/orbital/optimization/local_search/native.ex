defmodule Orbital.Optimization.LocalSearch.Native do
  @moduledoc false
  @on_load :load
  def load do
    :ok = :erlang.load_nif(:filename.join(:code.priv_dir(:orbital_optimization), ~c"ranking"), 0)
    # Probe the executing VM. Compilers can fold arithmetic on literals.
    inputs = [
      Integer.pow(2, 116) + Integer.pow(2, 63) + 1,
      Integer.pow(2, 65) - 2049,
      Integer.pow(2, 64) + 2049
    ]

    profile =
      case {:erlang.system_info(:wordsize), Enum.map(inputs, &float_bits/1)} do
        {8, [0x4730000000000000, 0x4400000000000000, 0x43F0000000000001]} -> :limbs64
        {8, [0x4730000000000001, 0x43FFFFFFFFFFFFFF, 0x43F0000000000001]} -> :nearest
        _ -> raise "unsupported integer conversion profile"
      end

    :persistent_term.put(__MODULE__, profile)
  end

  defp float_bits(i) do
    <<bits::64>> = <<i + 0.0::float>>
    bits
  end

  def profile, do: :persistent_term.get(__MODULE__)

  def scores(rows) do
    limbs = profile() == :limbs64

    case score_small(rows, limbs) do
      :dirty -> score_batch(rows, limbs)
      scores -> scores
    end
  end

  def rank(rows, direction, seed_index) do
    limbs = profile() == :limbs64
    maximize = direction == :maximize

    result =
      case rank_small(rows, maximize, limbs, seed_index) do
        :dirty -> rank_batch(rows, maximize, limbs, seed_index)
        result -> result
      end

    case result do
      :overflow -> raise ArithmeticError
      {count, order} -> wide_deltas(List.to_tuple(rows), count, order, maximize, seed_index)
      result -> result
    end
  end

  # Arbitrary-size integers keep OTP subtraction, including conversion failures.
  # The native order already contains the winner and every tie decision.
  defp wide_deltas(rows, count, order, maximize, seed_index) do
    {_, _, seed, eligible} = elem(rows, seed_index)

    improvement =
      if eligible and count > 0 do
        {i, :selected} = hd(order)
        {_, _, best, _} = elem(rows, i)
        if maximize, do: best - seed, else: seed - best
      end

    deltas =
      Enum.map(order, fn {i, relation} ->
        {_, _, score, _} = elem(rows, i)
        {i, relation, score - seed}
      end)

    {count, deltas, improvement}
  end

  defp score_small(_rows, _limbs), do: :erlang.nif_error(:not_loaded)
  defp score_batch(_rows, _limbs), do: :erlang.nif_error(:not_loaded)
  defp rank_small(_rows, _maximize, _limbs, _seed_index), do: :erlang.nif_error(:not_loaded)
  defp rank_batch(_rows, _maximize, _limbs, _seed_index), do: :erlang.nif_error(:not_loaded)
end
