defmodule OrbitalDynamics.FeedbackContractParityTest do
  use ExUnit.Case, async: true

  test "runtime accepts the published examples and rejects the independent validator mutations" do
    examples = %{
      "realized_activity.v2" => "bound_activity",
      "tracking_input.v1" => "tracking_embedded"
    }

    read = fn name -> File.read!("study_results/#{name}.json") |> JSON.decode!() end

    for name <-
          Map.values(examples) ++
            ~w(realized_activity_v2 realized_state_snapshot_v3 tracking_reference) do
      assert {:ok, _} = Orbital.Artifact.Catalog.validate(read.(name))
    end

    mutations = File.read!("../../tools/schema_conformance/negatives.json") |> JSON.decode!()

    for %{"fixture" => contract, "path" => path} = mutation <- mutations,
        Map.has_key?(examples, contract) do
      row = read.(examples[contract])

      invalid =
        if mutation["remove"],
          do: elem(pop_in(row, path), 1),
          else: put_in(row, path, mutation["value"])

      assert {:error, %{"errors" => [issue | _]}} = Orbital.Artifact.Catalog.validate(invalid)
      expected = Enum.map_join(Map.get(mutation, "at", path), &"/#{&1}")
      assert Orbital.Artifact.Spec.issue_pointer(issue, invalid) == expected
    end
  end
end
