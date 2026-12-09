defmodule Orbital.OrbitData.EvidenceValues do
  @moduledoc """
  Bounded text, token and field access helpers over untrusted accepted-state evidence.
  """

  alias Orbital.Artifact.JsonSafety.Bounds
  alias Orbital.Artifact.JsonSafety.PublicFields
  alias Orbital.OrbitData.EvidenceSpec

  @max_binary_bytes EvidenceSpec.max_binary_bytes()
  @max_map_entries EvidenceSpec.max_map_entries()

  @doc false
  def fetch_public_field(map, key), do: PublicFields.fetch(map, key, @max_map_entries)

  @doc false
  def bounded_binary(value) do
    case Bounds.binary(value, @max_binary_bytes) do
      {:ok, value} -> {:ok, value}
      {:error, :oversize} -> {:error, "accepted_state_evidence_binary_oversize"}
      {:error, :invalid_utf8} -> {:error, "accepted_state_evidence_invalid_utf8"}
    end
  end

  @doc false
  def map_field(map, key) do
    case fetch_public_field(map, key) do
      {:ok, %{} = value} -> value
      _value -> %{}
    end
  end

  @doc false
  def field(map, key, default \\ nil)

  def field(%{} = map, key, default) do
    case fetch_public_field(map, key) do
      {:ok, value} -> value
      _result -> default
    end
  end

  def field(_map, _key, default), do: default

  @doc false
  def field_present?(%{} = map, key), do: match?({:ok, _value}, fetch_public_field(map, key))

  @doc false
  def exact_bounded_text(value) when is_binary(value) do
    case bounded_binary(value) do
      {:ok, value} -> value
      {:error, _reason} -> nil
    end
  end

  def exact_bounded_text(value) when is_atom(value), do: atom_value_token(value)
  def exact_bounded_text(_value), do: nil

  @doc false
  def nonempty_exact_text(value) do
    case exact_bounded_text(value) do
      "" -> nil
      text when is_binary(text) -> text
      nil -> nil
    end
  end

  @doc false
  def nonempty_binary_text(value) when is_binary(value) do
    case bounded_binary(value) do
      {:ok, ""} -> nil
      {:ok, value} -> value
      {:error, _reason} -> nil
    end
  end

  def nonempty_binary_text(_value), do: nil

  @doc false
  def invalid_text_detail(nil), do: "nil"
  def invalid_text_detail(""), do: "empty"
  def invalid_text_detail(value) when is_atom(value), do: "unsupported_atom"
  def invalid_text_detail(value), do: encoded_value(value)

  @doc false
  def normalized_value(nil), do: nil
  def normalized_value(false), do: "false"
  def normalized_value(true), do: "true"

  def normalized_value(value) when is_binary(value) do
    case bounded_binary(value) do
      {:ok, value} ->
        value
        |> String.trim()
        |> String.downcase()

      {:error, _reason} ->
        nil
    end
  end

  def normalized_value(value) when is_atom(value), do: atom_value_token(value)
  def normalized_value(_value), do: nil

  @doc false
  def encoded_value(value) when is_binary(value) do
    case bounded_binary(value) do
      {:ok, value} -> value
      {:error, reason} -> reason
    end
  end

  def encoded_value(value) when is_atom(value) do
    case atom_value_token(value) do
      nil -> "unsupported_atom"
      token -> token
    end
  end

  def encoded_value(value) when is_integer(value),
    do: if(Bounds.integer?(value), do: "integer", else: "oversize_integer")

  def encoded_value(value) when is_float(value),
    do: if(Bounds.number?(value), do: "float", else: "invalid_float")

  def encoded_value(value) when is_pid(value), do: "pid"
  def encoded_value(value) when is_reference(value), do: "reference"
  def encoded_value(value) when is_function(value), do: "function"
  def encoded_value(_value), do: "unsupported_term"

  @doc false
  def atom_value_token(:accepted), do: "accepted"
  def atom_value_token(:authenticated), do: "authenticated"
  def atom_value_token(:byte_identity_not_authenticated), do: "byte_identity_not_authenticated"

  def atom_value_token(:candidate_refresh_evidence_authority_carried),
    do: "candidate_refresh_evidence_authority_carried"

  def atom_value_token(:clean), do: "clean"
  def atom_value_token(:earth_inertial_j2000), do: "earth_inertial_j2000"
  def atom_value_token(:EME2000), do: "EME2000"
  def atom_value_token(:explicit_ccsds_units), do: "explicit_ccsds_units"
  def atom_value_token(:failed), do: "failed"
  def atom_value_token(:ICRF), do: "ICRF"
  def atom_value_token(:implicit_ccsds_units), do: "implicit_ccsds_units"
  def atom_value_token(:km), do: "km"
  def atom_value_token(:"km**2"), do: "km**2"
  def atom_value_token(:"km**2/s"), do: "km**2/s"
  def atom_value_token(:"km**2/s**2"), do: "km**2/s**2"

  def atom_value_token(:matrix_exported_metadata_only_no_propagation),
    do: "matrix_exported_metadata_only_no_propagation"

  def atom_value_token(:matrix_imported_metadata_only_no_propagation),
    do: "matrix_imported_metadata_only_no_propagation"

  def atom_value_token(:metadata_only_not_consumed), do: "metadata_only_not_consumed"
  def atom_value_token(:metadata_only_no_propagation), do: "metadata_only_no_propagation"
  def atom_value_token(:metadata_only_not_propagated), do: "metadata_only_not_propagated"
  def atom_value_token(:no_scheduler_authorization), do: "no_scheduler_authorization"

  def atom_value_token(:no_covariance_filtering_or_propagation),
    do: "no_covariance_filtering_or_propagation"

  def atom_value_token(:no_decision_authority), do: "no_decision_authority"

  def atom_value_token(:no_external_covariance_truth_validation),
    do: "no_external_covariance_truth_validation"

  def atom_value_token(:no_signature_or_declared_authority_authentication),
    do: "no_signature_or_declared_authority_authentication"

  def atom_value_token(:not_authenticated), do: "not_authenticated"
  def atom_value_token(:not_present), do: "not_present"
  def atom_value_token(:passed), do: "passed"
  def atom_value_token(:planning_accepted), do: "planning_accepted"
  def atom_value_token(:review_required), do: "review_required"
  @epoch_scales Orbital.Foundation.Epoch.scales()
  def atom_value_token(scale) when scale in @epoch_scales, do: Atom.to_string(scale)
  def atom_value_token(:unsupported), do: "unsupported"
  def atom_value_token(:x_dot_km_s), do: "x_dot_km_s"
  def atom_value_token(:x_km), do: "x_km"
  def atom_value_token(:y_dot_km_s), do: "y_dot_km_s"
  def atom_value_token(:y_km), do: "y_km"
  def atom_value_token(:z_dot_km_s), do: "z_dot_km_s"
  def atom_value_token(:z_km), do: "z_km"
  def atom_value_token(_value), do: nil
end
