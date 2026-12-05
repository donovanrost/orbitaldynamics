defmodule OrbitalDynamics.Activity.Normalize.RelationshipContext do
  @moduledoc false

  alias Orbital.Artifact.Encoding

  def build(activity, stable_id_validation) do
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
    OrbitalDynamics.Activity.Normalize.RelationshipPolicy.dependency_activity_ids(
      activity,
      &first_value/2,
      fn value, map_keys -> normalize_id_list(value, map_keys, stable_id_validation) end
    )
  end

  def duplicate_dependency_activity_ids(activity, stable_id_validation) do
    OrbitalDynamics.Activity.Normalize.RelationshipPolicy.duplicate_dependency_activity_ids(
      activity,
      &first_value/2,
      fn value, map_keys -> duplicate_id_list(value, map_keys, stable_id_validation) end
    )
  end

  def dependency_timeline_ids(activity, stable_id_validation) do
    OrbitalDynamics.Activity.Normalize.RelationshipPolicy.dependency_timeline_ids(
      activity,
      &first_value/2,
      fn value, map_keys -> normalize_map_id_list(value, map_keys, stable_id_validation) end,
      fn value, map_keys -> normalize_id_list(value, map_keys, stable_id_validation) end
    )
  end

  def duplicate_dependency_timeline_ids(activity, stable_id_validation) do
    OrbitalDynamics.Activity.Normalize.RelationshipPolicy.duplicate_dependency_timeline_ids(
      activity,
      &first_value/2,
      fn value, map_keys -> duplicate_map_id_list(value, map_keys, stable_id_validation) end,
      fn value, map_keys -> duplicate_id_list(value, map_keys, stable_id_validation) end
    )
  end

  def exclusive_with_activity_ids(activity, stable_id_validation) do
    OrbitalDynamics.Activity.Normalize.RelationshipPolicy.exclusive_with_activity_ids(
      activity,
      &first_value/2,
      fn value, map_keys -> normalize_id_list(value, map_keys, stable_id_validation) end
    )
  end

  def duplicate_exclusivity_activity_ids(activity, stable_id_validation) do
    OrbitalDynamics.Activity.Normalize.RelationshipPolicy.duplicate_exclusivity_activity_ids(
      activity,
      &first_value/2,
      fn value, map_keys -> duplicate_id_list(value, map_keys, stable_id_validation) end
    )
  end

  def exclusive_with_timeline_ids(activity, stable_id_validation) do
    OrbitalDynamics.Activity.Normalize.RelationshipPolicy.exclusive_with_timeline_ids(
      activity,
      &first_value/2,
      fn value, map_keys -> normalize_map_id_list(value, map_keys, stable_id_validation) end,
      fn value, map_keys -> normalize_id_list(value, map_keys, stable_id_validation) end
    )
  end

  def duplicate_exclusivity_timeline_ids(activity, stable_id_validation) do
    OrbitalDynamics.Activity.Normalize.RelationshipPolicy.duplicate_exclusivity_timeline_ids(
      activity,
      &first_value/2,
      fn value, map_keys -> duplicate_map_id_list(value, map_keys, stable_id_validation) end,
      fn value, map_keys -> duplicate_id_list(value, map_keys, stable_id_validation) end
    )
  end

  defp first_value(activity, keys) do
    OrbitalDynamics.Activity.Normalize.FieldValuePolicy.first_value(activity, keys)
  end

  defp normalize_id_list(value, map_keys, stable_id_validation) do
    OrbitalDynamics.Activity.Normalize.ReferenceIdPolicy.normalize(
      value,
      map_keys,
      fn id -> stable_activity_id?(id, stable_id_validation) end
    )
  end

  defp duplicate_id_list(value, map_keys, stable_id_validation) do
    OrbitalDynamics.Activity.Normalize.ReferenceIdPolicy.duplicates(
      value,
      map_keys,
      fn id -> stable_activity_id?(id, stable_id_validation) end
    )
  end

  defp normalize_map_id_list(value, map_keys, stable_id_validation) do
    OrbitalDynamics.Activity.Normalize.ReferenceIdPolicy.normalize_maps(
      value,
      map_keys,
      fn id -> stable_activity_id?(id, stable_id_validation) end
    )
  end

  defp duplicate_map_id_list(value, map_keys, stable_id_validation) do
    OrbitalDynamics.Activity.Normalize.ReferenceIdPolicy.duplicate_maps(
      value,
      map_keys,
      fn id -> stable_activity_id?(id, stable_id_validation) end
    )
  end

  defp stable_activity_id?(id, stable_id_validation) do
    OrbitalDynamics.Timeline.StableIdentifierPolicy.valid?(id, stable_id_validation)
  end

  defp activity_allow_overlap(activity) do
    OrbitalDynamics.Activity.Normalize.BooleanPolicy.allow_overlap(activity)
  end
end
