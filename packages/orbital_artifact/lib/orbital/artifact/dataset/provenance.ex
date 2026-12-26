defmodule Orbital.Artifact.Dataset.Provenance do
  @moduledoc "Attribution and reproducibility metadata for a sealed reference collection."
  use Orbital.Artifact.Spec, fragment: true, closed: true

  field :licence, :object, closed: true, required: true do
    field :attribution, :string, required: true, min: 1
    field :redistribution, enum(~w(clear unclear)), required: true
    field :texts, list_of(:string), required: true
    field :spdx, :string, min: 1
    field :note, :string, min: 1
  end

  field :generator, :object, required: true, closed: true do
    field :tools, list_of({:object, [], closed: true}), required: true, min: 1 do
      field :name, :string, required: true, min: 1
      field :version, :string, min: 1
      field :uri, :string, min: 1
    end

    field :entries, list_of(:string), required: true

    field :inputs, list_of({:object, [], closed: true}), required: true do
      field :name, :string, required: true, min: 1
      field :sha256, :string, required: true, pattern: Orbital.Artifact.Patterns.sha256()
    end

    field :environment, :map
    field :generated_at, :string, min: 1
    field :retrieved_on, :string, min: 1
    field :verified_on, :string, min: 1
  end

  field :description, :string, min: 1
  field :tolerance_rationale, :string, min: 1
end
