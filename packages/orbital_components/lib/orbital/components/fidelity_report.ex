defmodule Orbital.Components.FidelityReport.Selected do
  @moduledoc false
  use Orbital.Artifact.Spec, fragment: true, closed: true
  alias Orbital.Components.{Binding, Fields}
  field :source, :string, required: true, const: "binding"
  field :selection, nested(Binding.Parameter), required: true
  field :value, :number, required: true
  field :spread_unused, :boolean, required: true
  field :ancestors, list_of(Fields.stem()), required: true
end

defmodule Orbital.Components.FidelityReport.UnboundParameter do
  @moduledoc false
  use Orbital.Artifact.Spec, fragment: true, closed: true
  field :source, :string, required: true, const: "not_bound"
end

defmodule Orbital.Components.FidelityReport.Authored do
  @moduledoc false
  use Orbital.Artifact.Spec, fragment: true, closed: true
  field :source, :string, required: true, const: "design_parameter"
  field :hardware_paths, list_of(Orbital.Components.Fields.text(), min: 1), required: true
  field :parameter, nested(Orbital.Components.Design.Parameter), required: true
end

defmodule Orbital.Components.FidelityReport.Fact do
  @moduledoc false
  use Orbital.Artifact.Spec, fragment: true, closed: true
  alias Orbital.Components.{Fact, Fields, Source}
  field :type, enum(~w(quantity text boolean curve)), required: true
  field :property, Fields.stem(), required: true
  field :source, Source.type(), required: true
  field :conditions, map_of(one_of([nested(Fact.NumericCondition), nested(Fact.TextCondition)]))
  field :usage, enum(~w(selected ancestor unused unclassified unbound)), required: true
  field :selected_by, list_of(Fields.stem()), required: true
  field :ancestor_of, list_of(Fields.stem()), required: true
  field :alternatives, map_of(enum(~w(equal different unrecorded))), required: true
  field :effects, list_of(Fields.stem()), required: true
end

defmodule Orbital.Components.FidelityReport.Effect do
  @moduledoc false
  use Orbital.Artifact.Spec, fragment: true, closed: true
  alias Orbital.Components.Fields
  field :id, Fields.stem(), required: true
  field :description, Fields.text(), required: true
  field :facts, list_of(Fields.stem()), required: true
end

defmodule Orbital.Components.FidelityReport.Pair do
  @moduledoc false
  use Orbital.Artifact.Spec, fragment: true, closed: true
  alias Orbital.Components.{Binding, FidelityReport, Fields}
  field :origin, nested(Orbital.Components.Origin.Layer)
  field :binding, nested(Binding.Pin), required: true

  field :model, :object, closed: true, required: true do
    field :id, Fields.text(), required: true
    field :variant, Fields.text(), required: true
  end

  field :validation_record, Fields.text()

  field :parameters,
        map_of(
          one_of([
            nested(FidelityReport.Selected),
            nested(FidelityReport.UnboundParameter),
            nested(FidelityReport.Authored)
          ])
        ),
        required: true

  field :facts, map_of(nested(FidelityReport.Fact)), required: true
  field :not_represented, list_of(nested(FidelityReport.Effect)), required: true
  field :out_of_scope, list_of(nested(FidelityReport.Effect)), required: true
end

defmodule Orbital.Components.FidelityReport.Entry do
  @moduledoc false
  use Orbital.Artifact.Spec, fragment: true, closed: true
  alias Orbital.Components.{FidelityReport, Fields}
  field :origin, nested(Orbital.Components.Origin.Record)
  field :instance, Fields.stem()
  field :quantity, integer(min: 1)

  field :component, :object, closed: true, required: true do
    field :id, Fields.record_id(), required: true
    field :record_revision, Fields.text(), required: true
    field :sha256, Fields.sha(), required: true
  end

  field :bindings, list_of(nested(FidelityReport.Pair)), required: true
  field :unbound_facts, map_of(nested(FidelityReport.Fact))
end

defmodule Orbital.Components.FidelityReport do
  @moduledoc "Use and pedigree of pinned component facts, plus each model variant's declared omissions."
  use Orbital.Artifact.Spec,
    contract: "component_fidelity_report.v1",
    family: "component_fidelity_report",
    version: 1,
    closed: true,
    json_boundary: true

  alias Orbital.Artifact.Dataset
  alias Orbital.Components.Fields
  schema_contract_field()
  field :scope, enum(~w(catalog design)), required: true
  field :catalog, :map, schema: Dataset.input_schema()
  field :compilation_sha256, Fields.sha()
  field :entries, list_of(nested(__MODULE__.Entry)), required: true

  def semantic_checks(report, path) do
    catalog = report["scope"] == "catalog"
    descriptor = report["catalog"]

    valid =
      is_map(descriptor) and
        match?(
          {:ok, %Dataset{kind: "component.catalog", members: [_ | _]}},
          Dataset.from_map(descriptor)
        )

    header =
      if catalog,
        do: valid and not Map.has_key?(report, "compilation_sha256"),
        else: is_nil(descriptor) and is_binary(report["compilation_sha256"])

    issues =
      for e <- report["entries"],
          not valid_entry?(e, catalog),
          do: issue(path, "entry inconsistent with report scope or bindings")

    if header,
      do: issues,
      else: [issue(path, "expected exact reference for report scope") | issues]
  end

  defp valid_entry?(e, true),
    do:
      not Map.has_key?(e, "instance") and not Map.has_key?(e, "quantity") and
        e["bindings"] == [] == Map.has_key?(e, "unbound_facts")

  defp valid_entry?(e, false),
    do:
      is_binary(e["instance"]) and is_integer(e["quantity"]) and e["bindings"] != [] and
        not Map.has_key?(e, "unbound_facts")
end
