defmodule Orbital.Assurance.Validation.DependencyPolicy do
  @moduledoc """
  The package/dependency policy for numerical backend modules.

  The caller supplies which backend implementations need which external package
  (`%{"nx" => [...], "exla" => [...]}`), so this module does not depend on the
  propagator registry.
  """

  @spec build(%{optional(String.t()) => [String.t()]}) :: map()
  def build(backends_by_package) when is_map(backends_by_package) do
    %{
      "policy_version" => 1,
      "required_dependencies" => [
        %{
          "package" => "nx",
          "version_requirement" => "~> 0.11",
          "reason" => "Nx-backed propagator modules compile unconditionally",
          "backend_modules" => Map.get(backends_by_package, "nx", [])
        }
      ],
      "optional_dependencies" => [
        %{
          "package" => "exla",
          "version_requirement" => "~> 0.11",
          "reason" => "EXLA-backed propagator modules are experimental accelerator candidates",
          "backend_modules" => Map.get(backends_by_package, "exla", [])
        }
      ],
      "backend_acceptance_policy" => "backend_acceptance_policy.v1",
      "decisions" => [
        "do_not_mark_nx_optional_while_nx_modules_compile_unconditionally",
        "keep_exla_optional_until_exla_backends_are_default_or_required",
        "treat_nx_and_exla_backends_as_experimental_accelerators_until_benchmark_evidence_supports_a_workload_specific_claim"
      ]
    }
  end
end
