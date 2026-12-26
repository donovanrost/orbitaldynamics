defmodule Orbital.MissionReference.Design.ArrayDrive do
  @moduledoc false
  alias Orbital.Artifact.Spec
  alias Orbital.MissionReference.Design.Inputs

  @ratings [
    {"min_deg", "deg"},
    {"max_deg", "deg"},
    {"max_rate_deg_s", "deg/s"},
    {"max_accel_deg_s2", "deg/s2"}
  ]
  def id, do: "mission_analysis.solar_array_drive"

  def fidelity_declaration do
    fields = for i <- 1..2, {name, unit} <- @ratings, do: {"j#{i}_#{name}", unit}

    slots =
      for {key, unit} <- [{"joint_count", "{count}"} | fields], into: %{} do
        {key,
         %{
           "unit" => unit,
           "property" => key,
           "required" => not String.starts_with?(key, "j2_"),
           "description" => "Solar array drive #{key}."
         }}
      end

    %{
      "schema_contract" => "model_fidelity_declaration.v1",
      "model" => %{"id" => id(), "variant" => "solar_array_drive_v1"},
      "validation_record" => id() <> ".solar_array_drive_v1",
      "component_kinds" => ["solar_array_drive"],
      "binding_parameters" => slots,
      "not_represented" => [],
      "out_of_scope" => [
        %{
          "id" => "mass",
          "description" => "Mass enters the dry mass budget.",
          "properties" => ["mass"],
          "conditions" => []
        }
      ]
    }
  end

  def attach(panels, entries) do
    refs = for e <- panels, m <- e.instance["mounting"], id = m["drive"], do: id
    drives = Map.new(entries, &{&1.instance["id"], &1})

    unless Enum.sort(refs) == Enum.sort(Map.keys(drives)),
      do: invalid("each installed drive requires exactly one panel reference")

    Enum.map(panels, &Map.put(&1, :drives, drives))
  end

  def panel(e, n) do
    mount = Enum.at(e.instance["mounting"], n - 1)

    if id = mount["drive"] do
      d = Map.fetch!(e.drives, id)
      [%{"joints" => js}] = d.instance["mounting"]
      count = d.values["joint_count"]

      unless count == length(js) and map_size(d.values) == 1 + 4 * length(js),
        do: invalid("joint count, mounting and ratings disagree")

      joints =
        for {j, i} <- Enum.with_index(js, 1) do
          path = "$.instances[#{d.index}].mounting[0].joints[#{i - 1}]"

          geometry =
            Map.new(j, fn {k, v} ->
              {k,
               Inputs.derived(v, "installed_joint", [
                 "#{path}.#{k}",
                 "$.instances[#{e.index}].mounting[#{n - 1}].drive",
                 d.path
               ])}
            end)

          for {key, _} <- @ratings, into: geometry, do: {key, Inputs.fact(d, "j#{i}_#{key}", 1)}
        end

      {drive, _} = Inputs.materialize(%{"joints" => joints})
      Orbital.Attitude.Articulation.new!(mount["normal_body"], drive)
      %{"drive" => %{"joints" => joints}}
    else
      %{}
    end
  rescue
    error in ArgumentError -> invalid(Exception.message(error))
  end

  defp invalid(reason), do: throw({:invalid_design, Spec.issue("$.instances", reason)})
end
