defmodule Orbital.Astro.ReferenceData.Ingested do
  @moduledoc "A typed reference value, its exact-byte descriptor and its validation report."
  @enforce_keys [:dataset, :value, :report]
  defstruct @enforce_keys ++ [:publication]
end
