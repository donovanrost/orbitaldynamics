defmodule Orbital.Bench.AttitudeProbe do
  @moduledoc false
  # Tests configure a fault on the executing VM, never on the receiving lane.
  def set(fault), do: :persistent_term.put(__MODULE__, fault)
  def reset, do: :persistent_term.erase(__MODULE__)
  defp fault, do: :persistent_term.get(__MODULE__, :none)

  def identity do
    case fault() do
      :mismatch -> %{"native" => "different"}
      _ -> %{"native" => "reference"}
    end
  end

  def execute({owner, count}, index) do
    if index == 0 and fault() == :block do
      send(owner, {:ready, self()})

      receive do
        :release -> :ok
      end
    end

    if index == 0 and fault() == :exit, do: exit(:shutdown)

    if index == 1,
      do: {:scenario_error, {:error, :invalid_input}, %{}},
      else: {:ok, {index, count}, %{}}
  end

  def deliver(owner, {ref, pid, [first | rest], elapsed} = message) do
    rows =
      case {first.index, fault()} do
        {0, :duplicate} ->
          send(owner, message)
          [first | rest]

        {0, :repeated_row} ->
          [first, first | rest]

        {0, :missing} ->
          rest

        {0, :alien} ->
          [%{first | index: -1} | rest]

        {0, :integrity} ->
          [%{first | payload: ["damaged"]} | rest]

        {0, :incompatible_build} ->
          [%{first | binding: :other} | rest]

        {0, :incompatible_input} ->
          [%{first | input: "other"} | rest]

        _ ->
          [first | rest]
      end

    send(owner, {ref, pid, rows, elapsed})
  end
end
