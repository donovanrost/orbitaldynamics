defmodule Orbital.Resources.ShadowHistory do
  @moduledoc false
  alias Orbital.Resources.ShadowFrame

  # Suppress the result on the worker before the coordinator loses the peer.
  def lose_result(executable, args) do
    {_, 0} = System.cmd(executable, args)
    :completed
  end

  def expected([name | ops], rows) do
    initial = %{image: "prior", high: 1, floor: 0, closed: false}

    {steps, _} =
      Enum.map_reduce(ops, initial, fn op, state ->
        {result, next} = step(op, state, rows)
        {"#{op}=#{result}:#{next.image}:#{next.high}", next}
      end)

    Enum.join([name | steps], " ") <> "\n"
  end

  defp step("reconnect", state, _), do: status(state)

  defp step(op, state, _) when op in ~w(restart rollback foreign flip clear) do
    image =
      Map.get(
        %{
          "rollback" => "prior",
          "foreign" => "foreign",
          "flip" => "flipped",
          "clear" => "cleared"
        },
        op,
        state.image
      )

    valid = {image, state.high} in [{"prior", 1}, {"next", 2}]
    status(%{state | image: image, closed: not valid})
  end

  defp step(_, %{closed: true} = state, _), do: status(state)

  defp step(op, state, rows) do
    id = if op in ~w(before half after ambiguous conflict), do: "nominal", else: op
    row = Map.fetch!(rows, id)
    hi = List.last(row["view"]["now"])
    <<rank, mask::little-32, present, deadline::little-64, _::binary>> = ShadowFrame.expected(row)
    next = if mask in [4, 32] or op == "conflict", do: state, else: %{state | floor: hi}
    time = if present == 1, do: deadline, else: "-"

    cond do
      op == "conflict" -> {"inhibit:16:-", state}
      hi < state.floor -> {"regressed:0:-", state}
      op == "torn" -> {"inhibit:32:-", %{state | closed: true}}
      state.image == "next" and rank == 2 -> {"inhibit:128:-", next}
      rank == 0 -> {"inhibit:#{mask}:-", next}
      rank == 1 -> {"defer:#{mask}:#{time}", next}
      op == "before" -> {"cut:0:-", %{next | closed: true}}
      op == "half" -> {"cut:0:-", %{next | image: "next", closed: true}}
      op == "after" -> {"cut:0:-", %{next | image: "next", high: 2, closed: true}}
      op == "ambiguous" -> status(%{next | image: "next", high: 2, closed: true})
      true -> {"release:#{mask}:-", %{next | image: "next", high: 2}}
    end
  end

  defp status(%{closed: true} = state), do: {"closed:32:-", state}
  defp status(state), do: {"ok:0:-", state}
end
