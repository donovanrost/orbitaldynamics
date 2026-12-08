defmodule Orbital.Artifact.JsonSafety.NormalizationTest do
  use ExUnit.Case, async: true
  alias Orbital.Artifact.JsonSafety

  test "canonical evidence and mixed inputs normalize identically" do
    expected = %{"row" => [1, 2.5, :null, true, false, "visible", %{"é" => []}]}
    assert JsonSafety.normalize_input!(expected, "sample") === expected

    assert JsonSafety.normalize_input!(
             %{row: [1, 2.5, nil, true, false, :visible, %{"é" => []}]},
             "sample"
           ) === expected
  end

  test "nested invalid data still reports the normalization diagnostic" do
    for {value, reason} <- [
          {%{:id => 1, "id" => 2}, "duplicate atom/string keys"},
          {%{<<255>> => 1}, "invalid UTF-8 object key"},
          {%{0 => "value"}, "non-string object key"},
          {<<255>>, "invalid UTF-8 string content"},
          {self(), "unsupported PID"},
          {%URI{}, "unsupported struct"}
        ] do
      error =
        assert_raise ArgumentError, fn ->
          JsonSafety.normalize_input!(%{"a" => [value]}, "sample")
        end

      assert error.message =~ "sample.a[0]"
      assert error.message =~ reason
    end
  end

  test "resource limits take precedence and retain the full path even with invalid keys" do
    bytes = JsonSafety.limits()["max_aggregate_bytes"]

    assert JsonSafety.normalize_input!(%{"k" => :binary.copy("x", bytes - 1)}, "sample")["k"]
           |> byte_size() == bytes - 1

    for {key, path} <- [
          {"k", "$.k"},
          {:k, "$.k"},
          {<<255>>, "$.<invalid_utf8_key>"},
          {42, "$.<non_string_key>"}
        ] do
      value = %{key => [nil, :binary.copy("x", bytes + 1)]}
      error = assert_raise ArgumentError, fn -> JsonSafety.normalize_input!(value, "sample") end
      assert error.message =~ "#{path}[1]: exceeds maximum aggregate JSON string byte budget"
    end

    assert [%{"path" => "custom.a[0]", "message" => "improper lists are not JSON arrays"}] =
             JsonSafety.errors(%{"a" => [[true | false]]}, "custom")
  end
end
