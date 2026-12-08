defmodule Orbital.Replanning.Schema.CampaignStrategyProducedSurfaceCase do
  @moduledoc false
  # Shared setup and assertions for the CampaignStrategy produced-surface contract tests. The tests
  # are split into several modules so ExUnit runs them in parallel.
  #
  #   * `strategy` is the small three-branch artifact (baseline plus two explicit what-if branches).
  #   * `rich_strategy` is the mid-size artifact with derived, ranked and combined branches; only
  #     the checks that need those branch kinds use it.

  use ExUnit.CaseTemplate

  import ExUnit.Assertions

  alias Orbital.Replanning.Contracts.CampaignStrategyProducedSurfaceContracts

  using do
    quote do
      import Orbital.Replanning.Schema.CampaignStrategyProducedSurfaceCase
    end
  end

  setup_all do
    %{
      strategy: read_json!("study_results/leo_constellation_campaign_strategy_v3_small.json"),
      rich_strategy: read_json!("study_results/leo_constellation_campaign_strategy_v3_mid.json")
    }
  end

  def read_json!(path) do
    path
    |> File.read!()
    |> :json.decode()
  end

  def assert_produced_errors(artifact) do
    errors = CampaignStrategyProducedSurfaceContracts.validate([], artifact)
    assert errors != []
    errors
  end

  def assert_produced_error(artifact, expected_path, expected_message) do
    errors = assert_produced_errors(artifact)

    assert Enum.any?(errors, fn error ->
             error["path"] == expected_path and
               (is_nil(expected_message) or error["message"] == expected_message)
           end)

    errors
  end

  def assert_produced_paths(artifact, expected_errors) do
    errors = assert_produced_errors(artifact)

    for {expected_path, expected_message} <- expected_errors do
      assert Enum.any?(errors, fn error ->
               error["path"] == expected_path and error["message"] == expected_message
             end)
    end

    errors
  end
end
