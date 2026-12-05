defmodule OrbitalDynamics.Propagators.BackendAcceptancePolicy do
  @moduledoc """
  Acceptance tiers for propagator backends.

  Scalar Elixir propagators are the reference default. Accelerated
  implementations are accepted only with reference-match and benchmark
  evidence for the workload being claimed.
  """

  def build do
    %{
      "schema_contract" => "backend_acceptance_policy.v1",
      "reference_backend" => %{
        "tier" => "reference_default",
        "implementations" => [
          "OrbitalDynamics.Propagators.TwoBody",
          "OrbitalDynamics.Propagators.J2"
        ],
        "validation_basis" => [
          "validation registry records",
          "curated internal reference fixtures",
          "fixed-step scalar Elixir execution"
        ]
      },
      "acceptance_tiers" => %{
        "reference_default" => %{
          "description" => "default planning backend for current artifacts",
          "requires_benchmark_artifact" => false,
          "requires_reference_match" => true
        },
        "experimental_accelerator" => %{
          "description" =>
            "usable for experiments and batch acceleration when reference outputs match",
          "requires_benchmark_artifact" => true,
          "requires_reference_match" => true,
          "speedup_claim" => "requires matching benchmark artifact for workload shape"
        },
        "external_service_adapter" => %{
          "description" => "future external or service backend boundary",
          "requires_benchmark_artifact" => true,
          "requires_reference_match" => true,
          "requires_provider_policy" => true
        }
      },
      "implementation_tiers" => %{
        "OrbitalDynamics.Propagators.TwoBody" => "reference_default",
        "OrbitalDynamics.Propagators.J2" => "reference_default",
        "OrbitalDynamics.Propagators.TwoBodyNx" => "experimental_accelerator",
        "OrbitalDynamics.Propagators.TwoBodyNxCompiled" => "experimental_accelerator",
        "OrbitalDynamics.Propagators.TwoBodyExlaCpu" => "experimental_accelerator",
        "OrbitalDynamics.Propagators.J2ExlaCpu" => "experimental_accelerator"
      },
      "comparison_requirements" => %{
        "same_manifest_or_scenario_set" => true,
        "same_outputs" => true,
        "numeric_tolerance_policy" => "validation_tolerance_policy.v1",
        "artifact_public_surface_match" => "required for product artifacts",
        "failure_isolation" => "failed scenarios must preserve scenario_id"
      },
      "benchmark_reference_cases" => [
        %{
          "id" => "benchmark.propagator.scalar_vs_batch_leo",
          "artifact_family" => "orbital_dynamics.benchmark",
          "minimum_modes" => ["scalar_direct", "scenario_runner"],
          "claim_scope" => "kernel/sample throughput by scenario count"
        },
        %{
          "id" => "benchmark.study.monte_carlo_scaling",
          "artifact_family" => "orbital_dynamics.study.benchmark",
          "minimum_modes" => ["local"],
          "claim_scope" => "study-level elapsed time and artifact overhead"
        }
      ],
      "known_limits" => [
        "no external reference-tool acceptance yet",
        "speedup claims are workload-specific",
        "Nx and EXLA backends remain experimental accelerators",
        "policy does not certify flight dynamics fidelity"
      ]
    }
  end

  @doc "Returns acceptance evidence requirements for one propagator implementation."
  def evidence(implementation) do
    policy = build()

    case OrbitalDynamics.Propagators.ImplementationKey.normalize(implementation) do
      {:ok, implementation_name} ->
        evidence(policy, implementation_name)

      :error ->
        {:error, :invalid_backend_implementation}
    end
  end

  defp evidence(policy, implementation_name) do
    with {:ok, tier} <- Map.fetch(policy["implementation_tiers"], implementation_name),
         {:ok, acceptance_tier} <- Map.fetch(policy["acceptance_tiers"], tier) do
      {:ok,
       %{
         "backend_acceptance_policy" => "backend_acceptance_policy.v1",
         "implementation" => implementation_name,
         "tier" => tier,
         "reference_backend" => tier == policy["reference_backend"]["tier"],
         "requires_reference_match" =>
           Map.get(acceptance_tier, "requires_reference_match", false),
         "requires_benchmark_artifact" =>
           Map.get(acceptance_tier, "requires_benchmark_artifact", false),
         "requires_provider_policy" =>
           Map.get(acceptance_tier, "requires_provider_policy", false),
         "comparison_requirements" => policy["comparison_requirements"],
         "acceptance_tier" => acceptance_tier,
         "known_limits" => policy["known_limits"]
       }}
    else
      :error -> {:error, {:unknown_backend_implementation, implementation_name}}
    end
  end
end
