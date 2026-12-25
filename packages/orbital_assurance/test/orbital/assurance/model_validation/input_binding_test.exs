defmodule Orbital.Assurance.ModelValidation.InputBindingTest do
  use ExUnit.Case, async: true
  alias Orbital.Assurance.ModelValidation.InputBinding

  test "exact content selects warnings and failures regardless of case or role name" do
    a = %{"role" => "orientation", "ref" => "eop@sha256:" <> String.duplicate("0", 64)}
    b = %{a | "ref" => "eop@sha256:" <> String.duplicate("1", 64)}
    ids = ~w(first second)
    inputs = %{"first" => [a], "second" => [b]}

    findings =
      for outcome <- ~w(pass allow warn fail) do
        %{
          "kind" => "earth_orientation",
          "ref" => a["ref"],
          "check" => "predicted",
          "measurement" => 1,
          "outcome" => outcome
        }
      end

    assert {:ok, bound} = InputBinding.bind(ids, inputs, findings)
    assert bound["first"]["findings"] == Enum.drop(findings, 2)
    assert bound["second"]["findings"] == []

    for invalid <- [
          Map.put(inputs, "extra", []),
          Map.delete(inputs, "second"),
          %{inputs | "first" => [a, b]},
          %{inputs | "first" => [b]},
          %{inputs | "second" => [%{b | "ref" => "bad"}]}
        ] do
      assert {:error, :invalid_input_binding} = InputBinding.bind(ids, invalid, findings)
    end
  end
end
