defmodule Orbital.Components.Compilation.Fact do
  @moduledoc false
  use Orbital.Artifact.Spec, fragment: true, closed: true
  field :instance, :string, required: true
  field :binding, :string, required: true
  field :parameter, :string, required: true
  field :fact, :string, required: true
  field :statistic, :string, required: true
  field :unit, :string, required: true
  field :unit_index, integer(min: 1)
end

defmodule Orbital.Components.Compilation.Parameter do
  @moduledoc false
  use Orbital.Artifact.Spec, fragment: true, closed: true
  field :name, :string, required: true
  field :subtree_path, :string, required: true
end

defmodule Orbital.Components.Compilation.Derivation do
  @moduledoc false
  use Orbital.Artifact.Spec, fragment: true, closed: true
  field :rule, :string, required: true
  field :inputs, list_of(:string, min: 1), required: true
end

defmodule Orbital.Components.Compilation.Bound do
  @moduledoc false
  use Orbital.Artifact.Spec, fragment: true, closed: true
  field :fact, nested(Orbital.Components.Compilation.Fact), required: true
end

defmodule Orbital.Components.Compilation.Authored do
  @moduledoc false
  use Orbital.Artifact.Spec, fragment: true, closed: true
  field :parameter, nested(Orbital.Components.Compilation.Parameter), required: true
end

defmodule Orbital.Components.Compilation.Derived do
  @moduledoc false
  use Orbital.Artifact.Spec, fragment: true, closed: true
  field :derived, nested(Orbital.Components.Compilation.Derivation), required: true
end

defmodule Orbital.Components.Compilation.Selection do
  @moduledoc false
  use Orbital.Artifact.Spec, fragment: true, closed: true
  alias Orbital.Components.{Binding, Fields}

  field :origin, :object, closed: true do
    field :component, nested(Orbital.Components.Origin.Record), required: true
    field :binding, nested(Orbital.Components.Origin.Layer), required: true
  end

  field :instance, Fields.stem(), required: true
  field :quantity, integer(min: 1), required: true
  field :binding, nested(Binding.Pin), required: true

  field :component, :object, required: true, closed: true do
    field :id, Fields.record_id(), required: true
    field :record_revision, Fields.text(), required: true
    field :sha256, Fields.sha(), required: true
  end

  field :model, :object, required: true, closed: true do
    field :id, Fields.text(), required: true
    field :variant, Fields.text(), required: true
  end
end

defmodule Orbital.Components.Compilation do
  @moduledoc "Content-addressed evidence for hardware compiled from a component snapshot."
  use Orbital.Artifact.Spec,
    contract: "spacecraft_design_compilation.v2",
    family: "spacecraft_design_compilation",
    version: 2,
    closed: true,
    json_boundary: true

  alias Orbital.Artifact.{Dataset, Encoding}
  alias Orbital.Components.Fields
  schema_contract_field()

  field :design, :object, required: true, closed: true do
    field :id, Fields.record_id(), required: true
    field :design_revision, Fields.text(), required: true
    field :sha256, Fields.sha(), required: true
  end

  field :catalog, :map, required: true, schema: Dataset.input_schema()
  field :selections, list_of(nested(__MODULE__.Selection)), required: true

  field :provenance,
        map_of(
          one_of([
            nested(__MODULE__.Bound),
            nested(__MODULE__.Authored),
            nested(__MODULE__.Derived)
          ])
        ),
        required: true

  field :mass_budget_sha256, Fields.sha(), required: true
  field :hardware_sha256, Fields.sha(), required: true

  def semantic_checks(%{"catalog" => descriptor}, path) do
    case Dataset.from_map(descriptor) do
      {:ok, %Dataset{kind: "component.catalog", members: [_ | _]}} -> []
      _ -> [issue("#{path}.catalog", "expected a component catalog collection descriptor")]
    end
  end

  def build(design, snapshot, entries, hardware, origins, mass_budget) do
    selections =
      for e <- entries do
        %{
          "origin" => %{
            "component" => snapshot.record_origins[e.record_key],
            "binding" => snapshot.binding_origins[e.binding_key]
          },
          "instance" => e.instance["id"],
          "quantity" => e.instance["quantity"],
          "binding" => e.pin,
          "component" => e.binding["component"],
          "model" => e.binding["model"]
        }
      end

    %{
      "schema_contract" => "spacecraft_design_compilation.v2",
      "design" =>
        Map.take(design, ~w(id design_revision))
        |> Map.put("sha256", Encoding.content_digest(design)),
      "catalog" => Dataset.to_map(snapshot.dataset),
      "mass_budget_sha256" => Encoding.content_digest(mass_budget),
      "hardware_sha256" => Encoding.content_digest(hardware),
      "selections" => selections,
      "provenance" => origins
    }
  end
end
