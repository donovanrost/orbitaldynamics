defmodule Orbital.Components.Fact.NumericCondition do
  @moduledoc false
  use Orbital.Artifact.Spec, fragment: true, closed: true
  field :value, :number, required: true
  field :unit, enum(Orbital.Components.Fields.units()), required: true
end

defmodule Orbital.Components.Fact.TextCondition do
  @moduledoc false
  use Orbital.Artifact.Spec, fragment: true, closed: true
  field :text, Orbital.Components.Fields.text(), required: true
end

defmodule Orbital.Components.Fact do
  @moduledoc false
  import Orbital.Artifact.Spec.Types

  def type,
    do:
      one_of([
        nested(__MODULE__.Quantity),
        nested(__MODULE__.Text),
        nested(__MODULE__.Boolean),
        nested(__MODULE__.Curve)
      ])

  defmacro fact_fields(type) do
    quote do
      alias Orbital.Components.{Fact, Fields, Source}
      field :type, :string, required: true, const: unquote(type)
      field :property, Fields.stem(), required: true

      field :conditions,
            map_of(one_of([nested(Fact.NumericCondition), nested(Fact.TextCondition)]),
              key_pattern: Fields.stem_pattern()
            )

      field :source, Source.type(), required: true
    end
  end
end

defmodule Orbital.Components.Fact.Quantity do
  @moduledoc false
  use Orbital.Artifact.Spec,
    fragment: true,
    closed: true,
    schema_keywords: %{
      "oneOf" => [
        %{
          "required" => ["value"],
          "not" => %{"anyOf" => Enum.map(~w(min typ max), &%{"required" => [&1]})}
        },
        %{
          "anyOf" => Enum.map(~w(min typ max), &%{"required" => [&1]}),
          "not" => %{"anyOf" => Enum.map(~w(value tolerance), &%{"required" => [&1]})}
        }
      ]
    }

  import Orbital.Components.Fact
  fact_fields("quantity")
  field :unit, enum(Orbital.Components.Fields.units()), required: true
  field :printed_unit, Orbital.Components.Fields.text()
  field :value, :number
  field :min, :number
  field :typ, :number
  field :max, :number

  field :tolerance, :object, closed: true do
    field :kind, enum(~w(absolute relative)), required: true
    field :plus, :number, min: 0, required: true
    field :minus, :number, min: 0, required: true
  end

  def semantic_checks(fact, path) do
    bounds = for key <- ~w(min typ max), Map.has_key?(fact, key), do: fact[key]

    cond do
      Map.has_key?(fact, "value") and bounds == [] ->
        []

      Map.has_key?(fact, "value") or bounds == [] ->
        [issue(path, "declare a value or range statistics")]

      Map.has_key?(fact, "tolerance") ->
        [issue(path, "tolerance requires a value")]

      bounds != Enum.sort(bounds) ->
        [issue(path, "expected min <= typ <= max")]

      true ->
        []
    end
  end
end

defmodule Orbital.Components.Fact.Text do
  @moduledoc false
  use Orbital.Artifact.Spec, fragment: true, closed: true
  import Orbital.Components.Fact
  fact_fields("text")
  field :value, Orbital.Components.Fields.text(), required: true
end

defmodule Orbital.Components.Fact.Boolean do
  @moduledoc false
  use Orbital.Artifact.Spec, fragment: true, closed: true
  import Orbital.Components.Fact
  fact_fields("boolean")
  field :value, :boolean, required: true
end

defmodule Orbital.Components.Fact.Axis do
  @moduledoc false
  use Orbital.Artifact.Spec, fragment: true, closed: true
  alias Orbital.Components.Fields
  field :quantity, Fields.stem(), required: true
  field :unit, enum(Fields.units()), required: true
  field :printed_unit, Fields.text()
end

defmodule Orbital.Components.Fact.Curve do
  @moduledoc false
  use Orbital.Artifact.Spec, fragment: true, closed: true
  import Orbital.Components.Fact
  fact_fields("curve")
  field :x, nested(Orbital.Components.Fact.Axis), required: true
  field :y, nested(Orbital.Components.Fact.Axis), required: true
  field :points, list_of(vector(2), min: 2), required: true

  def semantic_checks(%{"points" => points}, path) do
    xs = Enum.map(points, &hd/1)
    pairs = Enum.zip(xs, tl(xs))

    if Enum.all?(pairs, fn {a, b} -> a < b end) or Enum.all?(pairs, fn {a, b} -> a > b end),
      do: [],
      else: [issue("#{path}.points", "expected strictly monotonic x coordinates")]
  end
end
