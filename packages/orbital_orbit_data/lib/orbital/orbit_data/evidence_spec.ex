defmodule Orbital.OrbitData.EvidenceSpec do
  @moduledoc """
  Limits and covariance vocabulary for accepted OrbitData evidence.
  """

  # Canonical operator-review packages currently carry up to 76 root fields.
  @max_map_entries 128

  @max_list_entries 128

  @max_binary_bytes 256

  @covariance_fields ~w(
    covariance_reference_frame
    covariance_epoch
    covariance_status
    covariance_component_order
    covariance_matrix_6x6
    covariance_unit_contract
    covariance_frame_binding
    covariance_epoch_binding
    covariance_numerical_check
    covariance_propagation_status
  )

  @complete_quality_fields ~w(
    covariance_matrix_6x6
    covariance_unit_contract
    covariance_frame_binding
    covariance_epoch_binding
    covariance_numerical_check
    covariance_propagation_status
    covariance_status
  )

  @allowed_covariance_statuses ~w(
    matrix_imported_metadata_only_no_propagation
    matrix_exported_metadata_only_no_propagation
    metadata_only_no_propagation
    metadata_only_not_propagated
    not_present
  )

  @component_order ~w(
    x_km
    y_km
    z_km
    x_dot_km_s
    y_dot_km_s
    z_dot_km_s
  )

  @supported_ref_frames ~w(EME2000 J2000 ICRF)

  @supported_unit_declarations ~w(implicit_ccsds_units explicit_ccsds_units)

  @supported_time_scales Enum.map(Orbital.Foundation.Epoch.scales(), &Atom.to_string/1)

  @covariance_numerical_check_name "normalized_principal_minors_nonnegative_relative_symmetric_6x6_bounded_float"

  @covariance_numerical_check_claim "deterministic_normalized_principal_minor_support_check_not_external_validation"

  def max_map_entries, do: @max_map_entries
  def max_list_entries, do: @max_list_entries
  def max_binary_bytes, do: @max_binary_bytes
  def covariance_fields, do: @covariance_fields
  def complete_quality_fields, do: @complete_quality_fields
  def allowed_covariance_statuses, do: @allowed_covariance_statuses
  def component_order, do: @component_order
  def supported_ref_frames, do: @supported_ref_frames
  def supported_unit_declarations, do: @supported_unit_declarations
  def supported_time_scales, do: @supported_time_scales
  def covariance_numerical_check_name, do: @covariance_numerical_check_name
  def covariance_numerical_check_claim, do: @covariance_numerical_check_claim
end
