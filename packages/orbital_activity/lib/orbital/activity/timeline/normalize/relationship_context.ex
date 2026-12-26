defmodule Orbital.Activity.Timeline.Normalize.RelationshipContext do
  @moduledoc false

  alias Orbital.Artifact.Encoding

  @inputs ~w(
    allow_overlap? allow_overlap dependencies dependency_activity_ids dependency_timeline_ids
    depends_on depends_on_activity_ids depends_on_timeline_ids duplicate_dependency_activity_ids
    duplicate_dependency_timeline_ids duplicate_exclusivity_activity_ids
    duplicate_exclusivity_timeline_ids exclusions exclusive_with exclusive_with_activity_ids
    exclusive_with_timeline_ids
  ) |> Map.from_keys(true)

  def build(activity, stable_id_validation) do
    if Orbital.Activity.Timeline.Sparse.present?(activity, @inputs),
      do: project(activity, stable_id_validation),
      else: %{}
  end

  defp project(activity, stable_id_validation) do
    %{
      "dependency_activity_ids" => dependency_activity_ids(activity, stable_id_validation),
      "dependency_timeline_ids" => dependency_timeline_ids(activity, stable_id_validation),
      "exclusive_with_activity_ids" =>
        exclusive_with_activity_ids(activity, stable_id_validation),
      "exclusive_with_timeline_ids" =>
        exclusive_with_timeline_ids(activity, stable_id_validation),
      "duplicate_dependency_activity_ids" =>
        duplicate_dependency_activity_ids(activity, stable_id_validation),
      "duplicate_dependency_timeline_ids" =>
        duplicate_dependency_timeline_ids(activity, stable_id_validation),
      "duplicate_exclusivity_activity_ids" =>
        duplicate_exclusivity_activity_ids(activity, stable_id_validation),
      "duplicate_exclusivity_timeline_ids" =>
        duplicate_exclusivity_timeline_ids(activity, stable_id_validation),
      "allow_overlap" => activity_allow_overlap(activity)
    }
    |> Encoding.compact_map()
  end

  def dependency_activity_ids(activity, stable_id_validation) do
    Orbital.Activity.Timeline.Normalize.RelationshipPolicy.dependency_activity_ids(
      activity,
      &first_value/2,
      fn value, map_keys -> normalize_id_list(value, map_keys, stable_id_validation) end
    )
  end

  def duplicate_dependency_activity_ids(activity, stable_id_validation) do
    Orbital.Activity.Timeline.Normalize.RelationshipPolicy.duplicate_dependency_activity_ids(
      activity,
      &first_value/2,
      fn value, map_keys -> duplicate_id_list(value, map_keys, stable_id_validation) end
    )
  end

  def dependency_timeline_ids(activity, stable_id_validation) do
    Orbital.Activity.Timeline.Normalize.RelationshipPolicy.dependency_timeline_ids(
      activity,
      &first_value/2,
      fn value, map_keys -> normalize_map_id_list(value, map_keys, stable_id_validation) end,
      fn value, map_keys -> normalize_id_list(value, map_keys, stable_id_validation) end
    )
  end

  def duplicate_dependency_timeline_ids(activity, stable_id_validation) do
    Orbital.Activity.Timeline.Normalize.RelationshipPolicy.duplicate_dependency_timeline_ids(
      activity,
      &first_value/2,
      fn value, map_keys -> duplicate_map_id_list(value, map_keys, stable_id_validation) end,
      fn value, map_keys -> duplicate_id_list(value, map_keys, stable_id_validation) end
    )
  end

  def exclusive_with_activity_ids(activity, stable_id_validation) do
    Orbital.Activity.Timeline.Normalize.RelationshipPolicy.exclusive_with_activity_ids(
      activity,
      &first_value/2,
      fn value, map_keys -> normalize_id_list(value, map_keys, stable_id_validation) end
    )
  end

  def duplicate_exclusivity_activity_ids(activity, stable_id_validation) do
    Orbital.Activity.Timeline.Normalize.RelationshipPolicy.duplicate_exclusivity_activity_ids(
      activity,
      &first_value/2,
      fn value, map_keys -> duplicate_id_list(value, map_keys, stable_id_validation) end
    )
  end

  def exclusive_with_timeline_ids(activity, stable_id_validation) do
    Orbital.Activity.Timeline.Normalize.RelationshipPolicy.exclusive_with_timeline_ids(
      activity,
      &first_value/2,
      fn value, map_keys -> normalize_map_id_list(value, map_keys, stable_id_validation) end,
      fn value, map_keys -> normalize_id_list(value, map_keys, stable_id_validation) end
    )
  end

  def duplicate_exclusivity_timeline_ids(activity, stable_id_validation) do
    Orbital.Activity.Timeline.Normalize.RelationshipPolicy.duplicate_exclusivity_timeline_ids(
      activity,
      &first_value/2,
      fn value, map_keys -> duplicate_map_id_list(value, map_keys, stable_id_validation) end,
      fn value, map_keys -> duplicate_id_list(value, map_keys, stable_id_validation) end
    )
  end

  defp first_value(activity, keys) do
    Orbital.Activity.Timeline.Normalize.FieldValuePolicy.first_value(activity, keys)
  end

  defp normalize_id_list(value, map_keys, stable_id_validation) do
    Orbital.Activity.Timeline.Normalize.ReferenceIdPolicy.normalize(
      value,
      map_keys,
      fn id -> stable_activity_id?(id, stable_id_validation) end
    )
  end

  defp duplicate_id_list(value, map_keys, stable_id_validation) do
    Orbital.Activity.Timeline.Normalize.ReferenceIdPolicy.duplicates(
      value,
      map_keys,
      fn id -> stable_activity_id?(id, stable_id_validation) end
    )
  end

  defp normalize_map_id_list(value, map_keys, stable_id_validation) do
    Orbital.Activity.Timeline.Normalize.ReferenceIdPolicy.normalize_maps(
      value,
      map_keys,
      fn id -> stable_activity_id?(id, stable_id_validation) end
    )
  end

  defp duplicate_map_id_list(value, map_keys, stable_id_validation) do
    Orbital.Activity.Timeline.Normalize.ReferenceIdPolicy.duplicate_maps(
      value,
      map_keys,
      fn id -> stable_activity_id?(id, stable_id_validation) end
    )
  end

  defp stable_activity_id?(id, stable_id_validation) do
    Orbital.Activity.Timeline.Rows.valid?(id, stable_id_validation)
  end

  defp activity_allow_overlap(activity) do
    Orbital.Activity.Timeline.Normalize.BooleanPolicy.allow_overlap(activity)
  end
end
