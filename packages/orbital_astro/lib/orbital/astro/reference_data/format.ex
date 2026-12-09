defmodule Orbital.Astro.ReferenceData.Format do
  @moduledoc """
  Extension point for an offline reference-data reader. Return the typed value and
  a JSON-safe report with UTC MJD coverage intervals and per-quantity segments.
  The facade supplies identity, caller provenance, format and kind.
  """
  @callback kind() :: String.t()
  @callback parse(binary(), keyword()) :: {:ok, term(), map()} | {:error, term()}
end
