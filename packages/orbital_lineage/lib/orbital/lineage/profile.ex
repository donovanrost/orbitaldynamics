defmodule Orbital.Lineage.Profile do
  @moduledoc """
  The vocabulary a lineage engine run is parameterised with, so that the engine itself names no
  application concepts.

    * `:scopes` - the names of sub-maps of the container searched before the container itself
      (the container is always searched last, under the empty scope name);
    * `:artifact_keys` - the container keys that hold wrapping result artifacts (a map or a list
      of maps);
    * `:artifact_contract` - the `schema_contract` of a wrapping artifact. A container with this
      contract counts as its own artifact when `self_artifact: true` is passed;
    * `:container_kinds` - `{kind, matcher}` for each kind of review container (package,
      manifest, ...) whose rows a family may rebuild into reports; `matcher.(row, review)` says
      whether a row of that kind belongs to the family's review declaration;
    * `:inherit` - `(report, artifact) -> report`, the trust-boundary policy applied to every
      report found inside a wrapping artifact. `inherit_provenance/2` is the default.

  A profile is built once by the application layer, for example
  `Orbital.Lineage.Profile.new(scopes: ["mission_state"], ...)`.
  """

  alias Orbital.Artifact.Encoding

  @enforce_keys []
  defstruct scopes: [],
            artifact_keys: [],
            artifact_contract: nil,
            container_kinds: [],
            inherit: &__MODULE__.inherit_provenance/2

  @type t :: %__MODULE__{
          scopes: [String.t()],
          artifact_keys: [String.t()],
          artifact_contract: String.t() | nil,
          container_kinds: [{String.t(), (map(), map() -> boolean())}],
          inherit: (term(), map() -> term())
        }

  @doc "Builds a profile from keyword options (see the module documentation)."
  @spec new(keyword()) :: t()
  def new(opts \\ []), do: struct!(__MODULE__, opts)

  @doc "An artifact's own trust boundary, else its provenance's, metadata's or assumptions' one."
  @spec trust_boundary(map()) :: term()
  def trust_boundary(artifact) do
    Map.get(artifact, "trust_boundary") ||
      get_in(artifact, ["provenance", "trust_boundary"]) ||
      get_in(artifact, ["metadata", "trust_boundary"]) ||
      get_in(artifact, ["assumptions", "trust_boundary"])
  end

  @doc """
  The default trust-boundary policy: the report gets the artifact's trust boundary as
  `provenance.trust_boundary` unless it already has one or the artifact has none.
  """
  @spec inherit_provenance(term(), map()) :: term()
  def inherit_provenance(%{} = report, %{} = artifact) do
    report = Encoding.encode_value(report)
    boundary = artifact |> Encoding.encode_value() |> trust_boundary()

    if boundary in [nil, ""] do
      report
    else
      boundary = Encoding.encode_value(boundary)

      Map.update(report, "provenance", %{"trust_boundary" => boundary}, fn
        %{} = provenance -> Map.put_new(provenance, "trust_boundary", boundary)
        _provenance -> %{"trust_boundary" => boundary}
      end)
    end
  end

  def inherit_provenance(reports, %{} = artifact) when is_list(reports),
    do: Enum.map(reports, &inherit_provenance(&1, artifact))

  def inherit_provenance(report, _artifact), do: report
end
