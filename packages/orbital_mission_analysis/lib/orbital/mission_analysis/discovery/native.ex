defmodule Orbital.MissionAnalysis.Discovery.Native do
  @moduledoc """
  Optional batched surface search over the reference J2 anchor grid.
  The adapter owns the source handle, packed site identity and certificates.
  Unsupported screens return nil. A batch may omit any request, which then
  takes the ordinary evaluation path with the same budget and ordering.
  """
  @callback available?() :: boolean()
  @callback prepare(term(), term(), number()) :: reference() | nil
  @callback index(list(), map(), term(), number(), number()) :: term()
  @callback screen(reference(), term(), integer(), list()) :: tuple() | nil
  @callback interiors(term(), term(), tuple(), term(), term()) :: map()
  @callback pack_site(map()) :: binary()
  @callback run(reference(), list(), struct(), struct()) :: map()
end
