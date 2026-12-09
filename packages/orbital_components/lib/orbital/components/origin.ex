defmodule Orbital.Components.Origin.Layer do
  @moduledoc false
  use Orbital.Artifact.Spec, fragment: true, closed: true
  field :id, Orbital.Components.Fields.stem(), required: true
  field :distribution, enum(~w(public restricted)), required: true
end

defmodule Orbital.Components.Origin.Record do
  @moduledoc false
  use Orbital.Artifact.Spec, fragment: true, closed: true
  field :id, Orbital.Components.Fields.stem(), required: true
  field :distribution, enum(~w(public restricted)), required: true
  field :documents, map_of(enum(~w(verified not_supplied unpinned))), required: true
  field :curation, enum(~w(reviewed unreviewed)), required: true
end
