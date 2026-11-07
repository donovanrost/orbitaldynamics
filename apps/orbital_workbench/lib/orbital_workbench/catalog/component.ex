defmodule OrbitalWorkbench.Catalog.Component do
  use Ecto.Schema
  import Ecto.Changeset
  alias OrbitalWorkbench.Catalog.Kind

  @primary_key {:id, :binary_id, autogenerate: true}
  schema "components" do
    field :kind, :string
    field :name, :string
    field :manufacturer, :string
    field :part_number, :string
    field :revision, :string
    field :origin, :string, default: "team"
    field :datasheet, :map, default: %{}
    field :sources, {:array, :map}, default: []
    field :notes, :string
    timestamps(type: :utc_datetime_usec)
  end

  def changeset(component, attrs) do
    changeset =
      component
      |> cast(attrs, [
        :kind,
        :name,
        :manufacturer,
        :part_number,
        :revision,
        :origin,
        :datasheet,
        :sources,
        :notes
      ])
      |> validate_required([:kind, :name, :origin])
      |> validate_length(:name, max: 120)
      |> validate_inclusion(:origin, ["built_in", "team"])
      |> validate_inclusion(:kind, Kind.ids())

    kind = get_field(changeset, :kind)
    validate_change(changeset, :datasheet, fn :datasheet, sheet -> Kind.validate(kind, sheet) end)
  end
end
