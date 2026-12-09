defmodule Orbital.Components.Source.Citation do
  @moduledoc false
  use Orbital.Artifact.Spec, fragment: true, closed: true
  alias Orbital.Components.Fields

  field :transcription, enum(~w(transcribed digitized)), required: true
  field :document, Fields.stem(), required: true

  field :locator, :object, required: true, closed: true, schema: %{"minProperties" => 1} do
    field :page, Fields.text()
    field :section, Fields.text()
    field :table, Fields.text()
    field :figure, Fields.text()
    field :row, Fields.text()
    field :column, Fields.text()
  end

  field :measurement, :object, closed: true do
    field :article, Fields.text(), required: true
    field :method, enum(~w(test inspection))
  end

  field :note, Fields.text()

  def semantic_checks(%{"locator" => locator}, path) when map_size(locator) == 0,
    do: [issue("#{path}.locator", "must locate the fact within the document")]

  def semantic_checks(_, _), do: []
end

defmodule Orbital.Components.Source.Derivation do
  @moduledoc false
  use Orbital.Artifact.Spec, fragment: true, closed: true
  alias Orbital.Components.Fields

  field :transcription, :string, const: "derived", required: true
  field :inputs, list_of(Fields.stem(), min: 1), required: true
  field :method, Fields.text(), required: true
  field :note, Fields.text()
end

defmodule Orbital.Components.Source.Assumption do
  @moduledoc false
  use Orbital.Artifact.Spec, fragment: true, closed: true
  alias Orbital.Components.Fields

  field :transcription, :string, const: "assumed", required: true
  field :basis, Fields.text(), required: true
  field :document, Fields.stem()
  field :note, Fields.text()
end

defmodule Orbital.Components.Source do
  @moduledoc false
  import Orbital.Artifact.Spec.Types

  def type,
    do:
      one_of([
        nested(__MODULE__.Citation),
        nested(__MODULE__.Derivation),
        nested(__MODULE__.Assumption)
      ])
end
