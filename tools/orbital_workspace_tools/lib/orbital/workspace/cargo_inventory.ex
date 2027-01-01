defmodule Orbital.Workspace.CargoInventory do
  @moduledoc false

  # Shared with the standalone Thumb check. Parse only at compilation time.
  def parse!(text) do
    text
    |> String.replace_suffix("\n", "")
    |> String.split("\n")
    |> Enum.reduce(%{}, fn row, members ->
      case String.split(row) do
        [class, owner, floor, dir] when class in ~w(portable host harness support) ->
          if Map.has_key?(members, dir), do: raise(ArgumentError, "Duplicate Cargo member #{dir}")
          Map.put(members, dir, %{class: class, owner: String.to_atom(owner), floor: floor})

        _ ->
          raise ArgumentError, "Invalid Cargo member row: #{row}"
      end
    end)
  end
end
