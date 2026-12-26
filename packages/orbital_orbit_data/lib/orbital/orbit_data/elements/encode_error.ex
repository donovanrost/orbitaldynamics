defmodule Orbital.OrbitData.EncodeError do
  @moduledoc """
  An unrepresentable mean element. TLE lines are 0 (name), 1 and 2, with
  one-based inclusive columns. OMM uses the CCSDS keyword. Batch row indices
  are zero-based and id is the catalog primary key when available.
  """
  defstruct [:keyword, :line, :columns, :field, :reason, :value, :row, :id]
end
