defmodule Orbital.Governance.Policy.Approval do
  @moduledoc """
  Shared adapter that applies an approval policy to a report row.

  Domain modules declare how to build approval requirements (and optional risk
  indicators) for a row; this module runs `Orbital.Governance.Policy.decide/5` and
  writes the standard decision fields onto the row.
  """

  alias Orbital.Governance.Policy

  @type builder :: (map() -> [map()] | {[map()], [map()]})

  @doc """
  Applies `approval_policy` to `subject`.

  `decision_id` names the policy branch. `builder` receives the subject and returns
  either a requirement list or `{requirements, risk_indicators}`. With a `nil` policy
  the subject is returned unchanged and `builder` is not called.

  Options: `:status_key` (default `"approval_status"`).
  """
  @spec apply(map(), map() | nil, String.t(), builder(), keyword()) :: map()
  def apply(subject, approval_policy, decision_id, builder, opts \\ [])

  def apply(subject, nil, _decision_id, _builder, _opts), do: subject

  def apply(subject, approval_policy, decision_id, builder, opts) do
    {requirements, risks} =
      case builder.(subject) do
        {requirements, risks} -> {requirements, risks}
        requirements when is_list(requirements) -> {requirements, []}
      end

    {status, requirements, rule_matches, decision} =
      Policy.decide(
        requirements,
        risks,
        %{"id" => decision_id, "events" => []},
        %{},
        approval_policy
      )

    subject
    |> Map.put(Keyword.get(opts, :status_key, "approval_status"), status)
    |> Map.put("approval_requirements", requirements)
    |> Map.put("approval_rule_matches", rule_matches)
    |> Map.put("policy_decision", decision)
  end
end
