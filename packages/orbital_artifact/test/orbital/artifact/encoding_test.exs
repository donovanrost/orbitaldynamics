defmodule Orbital.Artifact.EncodingTest do
  use ExUnit.Case, async: true

  alias Orbital.Artifact.Encoding

  doctest Orbital.Artifact.Encoding

  defmodule Sample do
    defstruct [:name, :kind]
  end

  describe "keys and scalars" do
    test "encode_key stringifies atoms only" do
      assert Encoding.encode_key(:a) == "a"
      assert Encoding.encode_key("a") == "a"
      assert Encoding.encode_key(1) == 1
    end

    test "key_string always returns a string" do
      assert Encoding.key_string("a") == "a"
      assert Encoding.key_string(:a) == "a"
      assert Encoding.key_string(1) == "1"
      assert Encoding.key_string([1]) == "[1]"
    end

    test "encode_scalar covers nil, :null, booleans, atoms and other terms" do
      assert Encoding.encode_scalar(nil) == nil
      assert Encoding.encode_scalar(:null) == nil
      assert Encoding.encode_scalar(false) == false
      assert Encoding.encode_scalar(:abc) == "abc"
      assert Encoding.encode_scalar("abc") == "abc"
      assert Encoding.encode_scalar({1, 2}) == {1, 2}
    end

    test "identity_text formats floats with six decimals" do
      assert Encoding.identity_text(0.1 + 0.2) == "0.300000"
      assert Encoding.identity_text("x") == "x"
      assert Encoding.identity_text(nil) == ""
    end
  end

  describe "containers" do
    test "stringify_keys handles structs, nesting and temporal values" do
      date = ~D[2026-01-02]
      datetime = ~U[2026-01-02 03:04:05Z]

      assert Encoding.stringify_keys(%Sample{name: :n, kind: nil}) ==
               %{"name" => "n", "kind" => nil}

      assert Encoding.stringify_keys(%{a: %{b: [%{c: :d}]}, t: datetime, d: date}) ==
               %{
                 "a" => %{"b" => [%{"c" => "d"}]},
                 "t" => "2026-01-02T03:04:05Z",
                 "d" => "2026-01-02"
               }

      assert Encoding.stringify_keys(~T[01:02:03]) == "01:02:03"
      assert Encoding.stringify_keys(~N[2026-01-02 03:04:05]) == "2026-01-02T03:04:05"
    end

    test "stringify_keys leaves tuples and keyword pairs alone, encode_value converts them" do
      assert Encoding.stringify_keys(%{a: {1, :b}}) == %{"a" => {1, :b}}
      assert Encoding.stringify_keys(a: 1) == [{:a, 1}]
      assert Encoding.encode_value(%{a: {1, :b}}) == %{"a" => [1, "b"]}
      assert Encoding.encode_value(a: 1) == %{"a" => 1}
      assert Encoding.encode_value([]) == []
      assert Encoding.encode_value([1, :a, nil]) == [1, "a", nil]
    end

    test "encode_value stringifies every map key" do
      assert Encoding.encode_value(%{1 => :a, {1, 2} => true, "k" => :null}) ==
               %{"1" => "a", "{1, 2}" => true, "k" => nil}

      assert Encoding.encode_value(%Sample{name: :n}) == %{"name" => "n", "kind" => nil}
    end

    test "compact_map drops only nil" do
      assert Encoding.compact_map(%{a: nil, b: false, c: "", d: [], e: 0}) ==
               %{b: false, c: "", d: [], e: 0}

      assert Encoding.compact_map(%{}) == %{}
    end

    test "maybe_put works on maps and keyword lists" do
      assert Encoding.maybe_put(%{}, :a, nil) == %{}
      assert Encoding.maybe_put(%{}, :a, "") == %{a: ""}
      assert Encoding.maybe_put([a: 1], :a, 2) == [a: 2]
      assert Encoding.maybe_put([a: 1], :b, nil) == [a: 1]
    end

    test "maybe_put_present also skips the empty string" do
      assert Encoding.maybe_put_present(%{}, :a, "") == %{}
      assert Encoding.maybe_put_present(%{}, :a, false) == %{a: false}
    end
  end

  describe "numbers" do
    test "numeric_or_nil returns floats or nil" do
      assert Encoding.numeric_or_nil(3) == 3.0
      assert Encoding.numeric_or_nil(3.5) == 3.5
      assert Encoding.numeric_or_nil(" 4 ") == 4.0
      assert Encoding.numeric_or_nil("1e3") == 1000.0
      assert Encoding.numeric_or_nil("") == nil
      assert Encoding.numeric_or_nil("1.5 km") == nil
      assert Encoding.numeric_or_nil(nil) == nil
      assert Encoding.numeric_or_nil(true) == nil
    end

    test "numeric_value keeps integers" do
      assert Encoding.numeric_value(3) == 3
      assert Encoding.numeric_value(3.5) == 3.5
      assert Encoding.numeric_value("3") == 3.0
      assert Encoding.numeric_value("x") == nil
      assert Encoding.numeric_value(:x) == nil
    end

    test "first_number and first_number_in return the first numeric hit" do
      assert Encoding.first_number([nil, :a, "2", 3]) == 2.0
      assert Encoding.first_number([nil]) == nil
      assert Encoding.first_number_in(%{a: "x", b: 5}, [:a, :b]) == 5.0
      assert Encoding.first_number_in(%{a: "x"}, [:a, :c]) == nil
    end
  end

  describe "stable identifiers" do
    test "stable_id? accepts strings, atoms and integers that match the pattern" do
      assert Encoding.stable_id?("a-1.b:c@d")
      assert Encoding.stable_id?(:abc)
      assert Encoding.stable_id?(42)
      refute Encoding.stable_id?(nil)
      refute Encoding.stable_id?("nil")
      refute Encoding.stable_id?("")
      refute Encoding.stable_id?("-lead")
      refute Encoding.stable_id?(1.5)
      refute Encoding.stable_id?([])
    end

    test "stable_id_string? is binary-only" do
      assert Encoding.stable_id_string?("abc")
      refute Encoding.stable_id_string?(:abc)
      refute Encoding.stable_id_string?(1)
      refute Encoding.stable_id_string?("nil")
    end

    test "stable_id_or_nil normalises or rejects" do
      assert Encoding.stable_id_or_nil("abc") == "abc"
      assert Encoding.stable_id_or_nil(:abc) == "abc"
      assert Encoding.stable_id_or_nil(7) == "7"
      assert Encoding.stable_id_or_nil("a b") == nil
      assert Encoding.stable_id_or_nil("nil") == nil
      assert Encoding.stable_id_or_nil(nil) == nil
      assert Encoding.stable_id_or_nil(%{}) == nil
    end
  end

  describe "canonical JSON and digests" do
    test "canonical_json sorts keys at every depth and is insensitive to key type" do
      left = %{b: [%{y: 1, x: nil}], a: :v}
      right = %{"a" => "v", "b" => [%{"x" => nil, "y" => 1}]}

      assert IO.iodata_to_binary(Encoding.canonical_json(left)) ==
               ~s({"a":"v","b":[{"x":null,"y":1}]})

      assert Encoding.canonical_json(left) == Encoding.canonical_json(right)
    end

    test "canonical_json encodes scalars" do
      assert IO.iodata_to_binary(Encoding.canonical_json("a\"b")) == ~s("a\\"b")
      assert IO.iodata_to_binary(Encoding.canonical_json(true)) == "true"
      assert IO.iodata_to_binary(Encoding.canonical_json(nil)) == "null"
      assert IO.iodata_to_binary(Encoding.canonical_json(:null)) == "null"
      assert IO.iodata_to_binary(Encoding.canonical_json(1.5)) == "1.5"
      assert IO.iodata_to_binary(Encoding.canonical_json([])) == "[]"
      assert IO.iodata_to_binary(Encoding.canonical_json(%{})) == "{}"
    end

    test "sha256_hex matches known vectors and accepts iodata" do
      assert Encoding.sha256_hex("") ==
               "e3b0c44298fc1c149afbf4c8996fb92427ae41e4649b934ca495991b7852b855"

      assert Encoding.sha256_hex(["a", ?b, "c"]) == Encoding.sha256_hex("abc")
    end

    test "content_digest ignores key order" do
      assert Encoding.content_digest(%{a: 1, b: 2}) == Encoding.content_digest(%{b: 2, a: 1})
      refute Encoding.content_digest(%{a: 1}) == Encoding.content_digest(%{a: 2})
    end

    test "canonical keys are unambiguous and errors include the path" do
      assert_raise ArgumentError, ~r/duplicate JSON key.*outer.*0.*x/, fn ->
        Encoding.canonical_json(%{"outer" => [%{"x" => 1, x: 2}]})
      end

      assert_raise ArgumentError, ~r/unsupported JSON key.*outer/, fn ->
        Encoding.canonical_json(%{"outer" => %{{:a, 1} => 1}})
      end

      assert_raise ArgumentError, ~r/duplicate JSON key/, fn ->
        Encoding.canonical_json(%{1 => true, "1" => false})
      end
    end
  end
end
