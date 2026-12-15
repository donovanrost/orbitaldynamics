defmodule OrbitalWorkbench.Workbench.Spacecraft do
  use Ecto.Schema
  import Ecto.Changeset
  @primary_key {:id, :binary_id, autogenerate: true}
  schema "spacecraft" do
    field :name, :string
    field :configuration, :map

    # Parts list and bus properties when the design is built from catalog components; see Catalog.Assembly.
    field :assembly, :map
    timestamps(type: :utc_datetime_usec)
  end

  def changeset(craft, attrs) do
    craft
    |> cast(attrs, [:name, :configuration, :assembly])
    |> update_change(:configuration, &OrbitalWorkbench.Missions.Conditions.hardware/1)
    |> validate_required([:name, :configuration])
    |> validate_length(:name, max: 80)
  end
end
