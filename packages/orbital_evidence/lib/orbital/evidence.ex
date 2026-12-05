defmodule Orbital.Evidence do
  @moduledoc """
  Dev/test-only evidence for the workspace: curated reference fixtures, the generic observation
  extractor that checks artifacts against them, and the external-truth and event-search
  verifications.

  The package is never a runtime dependency (`only: [:dev, :test]`).

    * `Orbital.Evidence.ReferenceFixtures`: curated expected values as priv JSON;
    * `Orbital.Evidence.Observations`: flat observations of an artifact, declared per contract
      as data;
    * `Orbital.Evidence.ExternalTruth`, `Orbital.Evidence.EventSearchCheck`,
      `Orbital.Evidence.AccessTimingContract`: frozen Orekit comparisons;
    * `Orbital.Evidence.TestSuite`: test profiling and duration-weighted sharding.

  The functions below are the fixture workflow: build observations of an artifact, verify one
  fixture, or roll every fixture up into a `validation_reference_fixture_report.v1`.
  """

  alias Orbital.Evidence.{
    Observations,
    ReferenceFixtureReport,
    ReferenceFixtures,
    ReferenceFixtureVerification
  }

  @doc "All curated reference fixtures by stable id."
  defdelegate reference_fixtures(), to: ReferenceFixtures, as: :all

  @doc "Fetches one curated reference fixture by stable id."
  defdelegate reference_fixture(id), to: ReferenceFixtures, as: :fetch

  @doc """
  Verifies observed values against a curated reference fixture.

  Observations are flat maps keyed by the fixture's expected fields; numbers and numeric
  vectors are compared within the fixture's declared tolerance.
  """
  defdelegate verify_reference_fixture(id, observations),
    to: ReferenceFixtureVerification,
    as: :verify

  @doc "Builds the deterministic report for all curated reference fixtures."
  defdelegate reference_fixture_report(observations_by_fixture),
    to: ReferenceFixtureReport,
    as: :build

  @doc "Builds the flat observations of `artifact` for the artifact `contract`."
  defdelegate artifact_observations(contract, artifact), to: Observations, as: :build
end
