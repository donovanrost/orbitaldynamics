defmodule Orbital.Evidence.AccessTimingContractTest do
  use ExUnit.Case, async: true

  alias Orbital.Evidence.AccessTimingContract

  test "retains the access contract for observations from the earlier eclipse manifest" do
    input = access_contract_input()

    old = %{
      input.bundle_identity
      | manifest_sha256: "e9b25436dccdee76352a1fc3ef7f7256efb2e3d9b2c6701ec2cf77a3654bd264"
    }

    assert {:ok, %{bundle_identity: ^old, status: :pass}} =
             AccessTimingContract.error_contract(%{input | bundle_identity: old})
  end

  test "builds the exact-case propagator-coupled access timing error contract" do
    authority = AccessTimingContract.authority()

    assert {:ok, evidence} =
             AccessTimingContract.error_contract(access_contract_input())

    assert evidence.schema == "propagator_coupled_access_timing_error_contract.v1"
    assert evidence.status == :pass
    assert evidence.validation_level == :validated

    assert evidence.bundle_identity.result_sha256 ==
             "88f0ab20bd24a78bda74cfa8091f9e0546e85eee0e2c4719bde988ad2c66649f"

    assert evidence.exact_case_input.station_longitude_deg == -60.0
    assert evidence.path_identity.propagator == "j2_drag"
    assert evidence.path_identity.access_boundaries == :aos_los_bracketed_bisection
    assert evidence.coverage.sample_count == 2_161
    assert evidence.coverage.reference_boundary_count == 4
    assert evidence.coverage.observed_boundary_count == 4
    assert evidence.convergence.boundary_count == 4
    assert evidence.convergence.converged_boundary_count == 4
    assert evidence.convergence.requested_root_tolerance_s == 1.0e-6
    assert evidence.convergence.maximum_achieved_root_error_bound_s <= 1.0e-6

    first_convergence = evidence.convergence.boundaries |> List.first()
    assert first_convergence.before_sample_index == 1_122
    assert first_convergence.after_sample_index == 1_123
    assert first_convergence.before_epoch_s == 11_220.0
    assert first_convergence.after_epoch_s == 11_230.0
    assert first_convergence.root_iterations == 23
    assert first_convergence.root_function_evaluations == 26
    assert first_convergence.event_time_bracket_s == 1.1920928955078125e-6
    assert first_convergence.event_time_tolerance_s == 5.9604644775390625e-7

    assert first_convergence.root_bracket_before_epoch_s >=
             first_convergence.before_epoch_s

    assert first_convergence.root_bracket_after_epoch_s <= first_convergence.after_epoch_s

    root_midpoint_s =
      first_convergence.root_bracket_before_epoch_s +
        (first_convergence.root_bracket_after_epoch_s -
           first_convergence.root_bracket_before_epoch_s) / 2.0

    assert abs(List.first(evidence.boundary_errors).observed_epoch_s - root_midpoint_s) <=
             authority.epoch_float_tolerance_s

    assert evidence.tolerance.allowed_maximum_s == 1.0e-3
    assert evidence.tolerance.observed_maximum_s < 1.0e-3
    assert Enum.all?(evidence.boundary_errors, & &1.within_tolerance)
    assert :no_continuous_combination_claim in evidence.known_limits
    assert :exact_interpolated_root_work_counts_not_admitted in evidence.known_limits
    assert :no_terrain_mask in evidence.known_limits
    assert :no_refraction_model in evidence.known_limits
  end

  test "admits the exact first-stop dyadic root bound without widening external error" do
    input = access_contract_input([0.0, 0.0, 0.0, 0.0])

    assert {:ok, evidence} =
             AccessTimingContract.error_contract(input)

    assert evidence.convergence.maximum_achieved_root_error_bound_s ==
             5.9604644775390625e-7

    assert evidence.convergence.maximum_final_root_bracket_s == 1.1920928955078125e-6
    assert evidence.tolerance.observed_maximum_s == 0.0
    assert evidence.bounded_claim == :exact_orekit_propagator_coupled_access_boundaries
  end

  test "fails closed for unsupported identity, incomplete convergence, and excess timing error" do
    input = access_contract_input()

    assert {:error, {:unsupported_access_timing_contract, :path_identity}} =
             input
             |> put_in([:path_identity, :frame], :teme)
             |> AccessTimingContract.error_contract()

    incomplete =
      update_in(
        input,
        [:observed_boundaries, Access.at(0), :convergence],
        &Map.delete(&1, :root_function_evaluations)
      )

    assert {:error,
            {:invalid_access_timing_contract, {:observed_boundary, 1, :convergence_shape}}} =
             AccessTimingContract.error_contract(incomplete)

    excessive =
      update_in(input, [:observed_boundaries, Access.at(0)], fn boundary ->
        epoch_s = boundary.epoch_s + 0.002
        half_width_s = boundary.convergence.event_time_tolerance_s

        %{
          boundary
          | epoch_s: epoch_s,
            convergence: %{
              boundary.convergence
              | root_bracket_before_epoch_s: epoch_s - half_width_s,
                root_bracket_after_epoch_s: epoch_s + half_width_s
            }
        }
      end)

    assert {:error, {:access_timing_error_exceeds_tolerance, evidence}} =
             AccessTimingContract.error_contract(excessive)

    assert evidence.status == :fail
    assert evidence.tolerance.observed_maximum_s > 1.0e-3
    refute List.first(evidence.boundary_errors).within_tolerance
  end

  test "rejects access boundary cardinality, order, and extra or missing keys" do
    input = access_contract_input()

    assert {:error, {:invalid_access_timing_contract, :observed_boundaries}} =
             input
             |> Map.update!(:observed_boundaries, &Enum.take(&1, 3))
             |> AccessTimingContract.error_contract()

    assert {:error, {:invalid_access_timing_contract, {:observed_boundary, 1, :type}}} =
             input
             |> Map.update!(:observed_boundaries, fn [first, second | rest] ->
               [second, first | rest]
             end)
             |> AccessTimingContract.error_contract()

    for malformed <- [Map.put(input, :unexpected, true), Map.delete(input, :coverage)] do
      assert {:error, {:invalid_access_timing_contract, :shape}} =
               AccessTimingContract.error_contract(malformed)
    end

    for malformed <- [
          update_in(input, [:observed_boundaries, Access.at(0)], &Map.put(&1, :unexpected, true)),
          update_in(input, [:observed_boundaries, Access.at(0)], &Map.delete(&1, :type))
        ] do
      assert {:error, {:invalid_access_timing_contract, {:observed_boundary, 1, :shape}}} =
               AccessTimingContract.error_contract(malformed)
    end

    for malformed <- [
          update_in(
            input,
            [:observed_boundaries, Access.at(0), :convergence],
            &Map.put(&1, :unexpected, true)
          ),
          update_in(
            input,
            [:observed_boundaries, Access.at(0), :convergence],
            &Map.delete(&1, :before_sample_index)
          )
        ] do
      assert {:error,
              {:invalid_access_timing_contract, {:observed_boundary, 1, :convergence_shape}}} =
               AccessTimingContract.error_contract(malformed)
    end
  end

  test "rejects non-finite access numerics before contract comparison" do
    for {label, nonfinite} <- nonfinite_float_values() do
      malformed =
        put_in(
          access_contract_input(),
          [:observed_boundaries, Access.at(0), :epoch_s],
          nonfinite
        )

      assert {:error, {:invalid_container, :metadata}} =
               AccessTimingContract.error_contract(malformed),
             "#{label} boundary epoch was admitted"
    end
  end

  test "binds final brackets to original samples and the reported midpoint" do
    input = access_contract_input([0.0, 0.0, 0.0, 0.0])

    wrong_sample_identity =
      put_in(
        input,
        [:observed_boundaries, Access.at(0), :convergence, :after_sample_index],
        1_124
      )

    assert {:error,
            {:invalid_access_timing_contract, {:observed_boundary, 1, :sample_bracket_identity}}} =
             AccessTimingContract.error_contract(wrong_sample_identity)

    outside_sample =
      put_in(
        input,
        [:observed_boundaries, Access.at(0), :convergence, :root_bracket_before_epoch_s],
        11_219.999_999
      )

    assert {:error,
            {:invalid_access_timing_contract,
             {:observed_boundary, 1, :root_bracket_outside_sample_bracket}}} =
             AccessTimingContract.error_contract(outside_sample)

    off_midpoint =
      update_in(input, [:observed_boundaries, Access.at(0)], fn boundary ->
        Map.update!(boundary, :epoch_s, &(&1 + 0.25e-6))
      end)

    assert {:error,
            {:invalid_access_timing_contract,
             {:observed_boundary, 1, :root_estimate_not_midpoint}}} =
             AccessTimingContract.error_contract(off_midpoint)
  end

  test "binds time-bracket work counts and admits only provable exact-sample roots" do
    input = access_contract_input([0.0, 0.0, 0.0, 0.0])

    wrong_time_bracket_counts =
      update_in(
        input,
        [:observed_boundaries, Access.at(0), :convergence, :root_function_evaluations],
        &(&1 + 1)
      )

    assert {:error,
            {:invalid_access_timing_contract,
             {:observed_boundary, 1, :iteration_evaluation_semantics}}} =
             AccessTimingContract.error_contract(wrong_time_bracket_counts)

    impossible_width_count =
      update_in(input, [:observed_boundaries, Access.at(0), :convergence], fn convergence ->
        %{convergence | root_iterations: 24, root_function_evaluations: 27}
      end)

    assert {:error,
            {:invalid_access_timing_contract, {:observed_boundary, 1, :time_bracket_recurrence}}} =
             AccessTimingContract.error_contract(impossible_width_count)

    nonzero_exact =
      put_in(
        input,
        [:observed_boundaries, Access.at(0), :convergence, :convergence],
        :exact_sample
      )

    assert {:error,
            {:invalid_access_timing_contract, {:observed_boundary, 1, :exact_root_zero_width}}} =
             AccessTimingContract.error_contract(nonzero_exact)

    endpoint_relabeling =
      update_in(input, [:observed_boundaries, Access.at(0)], fn boundary ->
        epoch_s = boundary.convergence.before_epoch_s

        %{
          boundary
          | epoch_s: epoch_s,
            convergence: %{
              boundary.convergence
              | convergence: :exact_interpolated_root,
                event_time_tolerance_s: 0.0,
                event_time_bracket_s: 0.0,
                root_bracket_before_epoch_s: epoch_s,
                root_bracket_after_epoch_s: epoch_s,
                root_bracket_before_margin_deg: 0.0,
                root_bracket_after_margin_deg: 0.0,
                root_estimate_margin_deg: 0.0,
                root_iterations: 1,
                root_function_evaluations: 3
            }
        }
      end)

    assert {:error, {:invalid_access_timing_contract, {:observed_boundary, 1, :convergence}}} =
             AccessTimingContract.error_contract(endpoint_relabeling)

    exact_sample =
      update_in(input, [:observed_boundaries, Access.at(0)], fn boundary ->
        epoch_s = boundary.convergence.before_epoch_s

        %{
          boundary
          | epoch_s: epoch_s,
            convergence: %{
              boundary.convergence
              | convergence: :exact_sample,
                event_time_tolerance_s: 0.0,
                event_time_bracket_s: 0.0,
                root_bracket_before_epoch_s: epoch_s,
                root_bracket_after_epoch_s: epoch_s,
                root_bracket_before_margin_deg: 0.0,
                root_bracket_after_margin_deg: 0.0,
                root_estimate_margin_deg: 0.0,
                root_iterations: 0,
                root_function_evaluations: 2
            }
        }
      end)

    assert {:error, {:access_timing_error_exceeds_tolerance, exact_sample_evidence}} =
             AccessTimingContract.error_contract(exact_sample)

    assert List.first(exact_sample_evidence.convergence.boundaries).convergence == :exact_sample

    interior_relabeling =
      update_in(exact_sample, [:observed_boundaries, Access.at(0)], fn boundary ->
        epoch_s = boundary.epoch_s + 0.5e-9

        %{
          boundary
          | epoch_s: epoch_s,
            convergence: %{
              boundary.convergence
              | root_bracket_before_epoch_s: epoch_s,
                root_bracket_after_epoch_s: epoch_s
            }
        }
      end)

    assert {:error,
            {:invalid_access_timing_contract,
             {:observed_boundary, 1, :iteration_evaluation_semantics}}} =
             AccessTimingContract.error_contract(interior_relabeling)
  end

  defp access_contract_input(errors \\ [0.0002, -0.0003, 0.0004, -0.0005]) do
    authority = AccessTimingContract.authority()

    observed_boundaries =
      authority.input.reference_boundaries
      |> Enum.zip(errors)
      |> Enum.with_index(1)
      |> Enum.map(fn {{reference, error_s}, index} ->
        epoch_s = reference.epoch_s + error_s

        %{
          type: reference.type,
          epoch_s: epoch_s,
          convergence: access_convergence(reference.type, epoch_s, index, authority)
        }
      end)

    Map.put(authority.input, :observed_boundaries, observed_boundaries)
  end

  defp access_convergence(type, epoch_s, _index, authority) do
    sample_step_s = authority.input.case_input.output_step_s
    path_identity = authority.input.path_identity
    before_sample_index = trunc(epoch_s / sample_step_s)
    before_epoch_s = before_sample_index * sample_step_s
    after_sample_index = before_sample_index + 1
    after_epoch_s = after_sample_index * sample_step_s
    final_bracket_width_s = 1.1920928955078125e-6
    final_half_width_s = final_bracket_width_s / 2.0

    {boundary, edge, before_margin, after_margin} =
      case type do
        "aos" -> {:aos, :start, -0.001, 0.001}
        "los" -> {:los, :end, 0.001, -0.001}
      end

    %{
      boundary: boundary,
      edge: edge,
      interpolation: :cubic_hermite_state,
      refinement_model: :aos_los_bracketed_bisection,
      root_solver: :bisection,
      root_function: :elevation_margin_deg,
      root_scope: :cubic_hermite_interpolated_state_geometry,
      root_solved: true,
      validation_level: :analysis,
      confidence: :bounded_root_in_interpolated_state,
      convergence: :time_bracket,
      requested_root_tolerance_s: path_identity.access_root_tolerance_s,
      event_time_tolerance_s: final_half_width_s,
      event_time_bracket_s: final_bracket_width_s,
      input_event_time_bracket_s: sample_step_s,
      before_epoch_s: before_epoch_s,
      after_epoch_s: after_epoch_s,
      before_sample_index: before_sample_index,
      after_sample_index: after_sample_index,
      root_bracket_before_epoch_s: epoch_s - final_half_width_s,
      root_bracket_after_epoch_s: epoch_s + final_half_width_s,
      root_bracket_before_margin_deg: before_margin,
      root_bracket_after_margin_deg: after_margin,
      root_estimate_margin_deg: 0.0,
      root_iterations: 23,
      root_function_evaluations: 26,
      root_max_iterations: path_identity.access_root_max_iterations,
      model_limits: authority.root_model_limits
    }
  end

  defp nonfinite_float_values do
    [
      {"nan", <<131, 70, 127, 248, 0, 0, 0, 0, 0, 1>>},
      {"positive infinity", <<131, 70, 127, 240, 0, 0, 0, 0, 0, 0>>},
      {"negative infinity", <<131, 70, 255, 240, 0, 0, 0, 0, 0, 0>>}
    ]
    |> Enum.flat_map(fn {label, bytes} ->
      case construct_nonfinite_float(bytes) do
        {:ok, value} -> [{label, value}]
        :error -> []
      end
    end)
  end

  defp construct_nonfinite_float(bytes) do
    {:ok, :erlang.binary_to_term(bytes)}
  rescue
    _error in [ArgumentError] -> :error
  end
end
