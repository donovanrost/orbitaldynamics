defmodule Orbital.Ccsds.GpOmmTest do
  use ExUnit.Case, async: true
  alias Orbital.Ccsds.{Omm, ParseError}

  @profile [profile: :gp_producer]
  @kvn File.read!(Path.join(__DIR__, "fixtures/g08.kvn"))
  @xml File.read!(Path.join(__DIR__, "fixtures/g10.xml"))

  for key <- ~w(CREATION_DATE ORIGINATOR OBJECT_NAME OBJECT_ID) do
    test "blank #{key} is distinct from a missing keyword in both encodings" do
      k = unquote(key)

      for {input, pattern, replacement} <- [
            {@kvn, ~r/^#{k}\s*=.*$/m, k <> " ="},
            {@xml, ~r/<#{k}>.*?<\/#{k}>/, "<#{k}/>"}
          ] do
        blank = String.replace(input, pattern, replacement)

        assert {:error, %ParseError{reason: :empty_value, keyword: ^k, line: line}} =
                 Omm.decode(blank)

        assert is_integer(line)

        assert {:ok,
                %{deviations: [%{kind: :blank_mandatory_value, keyword: ^k, line: ^line}]} = m} =
                 Omm.decode(blank, @profile)

        assert {:error, %ParseError{}} = Omm.encode(m)

        assert {:error, %ParseError{reason: :missing_keyword, keyword: ^k}} =
                 Omm.decode(String.replace(input, pattern, ""), @profile)
      end
    end
  end

  test "leading decimals only relax real KVN values" do
    for {key, val} <- [
          {"ECCENTRICITY", ".0123"},
          {"BSTAR", "-.12E-4"},
          {"MEAN_MOTION_DOT", "+.34e+2"},
          {"CX_X", ".2"}
        ] do
      input = String.replace(@kvn, ~r/^#{key}\s*=.*$/m, "#{key} = #{val}")
      assert {:error, %{reason: :invalid_number, keyword: ^key, line: line}} = Omm.decode(input)

      assert {:ok, %{deviations: [%{kind: :leading_decimal_point, keyword: ^key, line: ^line}]}} =
               Omm.decode(input, @profile)
    end

    for {k, v} <- [
          {"NORAD_CAT_ID", ".5"},
          {"CENTER_NAME", ""},
          {"BSTAR", "."},
          {"BSTAR", "-.E2"},
          {"BSTAR", ".5 [m]"},
          {"EPOCH", "not-an-epoch"}
        ] do
      assert {:error, _} =
               Omm.decode(String.replace(@kvn, ~r/^#{k}\s*=.*$/m, "#{k} = #{v}"), @profile)
    end

    assert {:ok, %{deviations: []}} = Omm.decode(@kvn)
    assert {:error, _} = Omm.decode(@kvn, profile: :other)
  end

  test "finite OMM XML doubles have their own lexical grammar" do
    for {text, n} <- [
          {".5", 0.5},
          {"5.", 5.0},
          {"10", 10.0},
          {"1E5", 100_000.0},
          {"-.23E-4", -0.000023},
          {"12.e2", 1200.0}
        ] do
      assert {:ok, %{segments: [s], deviations: []}} =
               Omm.decode(String.replace(@xml, "0.0001", text))

      assert s.blocks.tle["BSTAR"] === n
    end

    for text <- ~w(INF -INF NaN . 1e999 1..2 .e2 1.2e999) do
      assert {:error, %{reason: :invalid_number}} =
               Omm.decode(String.replace(@xml, "0.0001", text), @profile)
    end
  end

  test "derivatives are conditional on theory" do
    input = String.replace(@kvn, ~r/^MEAN_MOTION_DDOT.*$/m, "")
    assert {:ok, _} = Omm.decode(input)

    for theory <- ~w(SGP PPT3) do
      assert {:error, %{keyword: "MEAN_MOTION_DDOT"}} =
               Omm.decode(String.replace(input, "SGP/SGP4", theory))
    end
  end

  test "KVN record boundaries, global line numbers and recovery" do
    prefix = @kvn <> "\n\n"
    broken = String.replace(@kvn, ~r/^BSTAR.*$/m, "BSTAR = invalid")
    bytes = prefix <> broken <> "\n" <> @kvn
    assert {:error, _} = Omm.decode(bytes)

    assert {:ok, [{:ok, a}, {:error, %{line: n, keyword: "BSTAR"}}, {:ok, b}]} =
             Omm.decode_all(bytes)

    assert a == b
    assert Enum.at(String.split(bytes, "\n"), n - 1) == "BSTAR = invalid"
    assert {:error, _} = Omm.decode_all("")
  end

  test "a container cannot silently discard comments outside records" do
    for opts <- [[], @profile] do
      assert {:error, %{reason: :unsupported_message}} =
               Omm.decode_all("COMMENT before\n" <> @kvn, opts)

      assert {:ok, [{:error, %{reason: :unexpected_block}}, {:ok, _}]} =
               Omm.decode_all(@kvn <> "\nCOMMENT between\n" <> @kvn, opts)

      assert {:ok, [{:error, %{reason: :unexpected_block}}]} =
               Omm.decode_all(@kvn <> "\nCOMMENT after", opts)
    end
  end

  test "catalog callback exceptions survive all parsers" do
    for exception <- [RuntimeError, ArgumentError, ArithmeticError] do
      callback = fn _, _ -> raise exception, "consumer failure" end

      for bytes <- [@kvn, @xml] do
        assert_raise exception, "consumer failure", fn ->
          Orbital.Ccsds.reduce_omm(bytes, [], nil, callback)
        end
      end

      assert_raise exception, "consumer failure", fn ->
        Orbital.Ccsds.Odm.GpJson.reduce("[{}]", nil, callback)
      end
    end
  end

  @record %{
    "EPOCH" => "2024-01-01T00:00:00.000000",
    "MEAN_MOTION" => 15,
    "ECCENTRICITY" => 0.001,
    "INCLINATION" => 90,
    "RA_OF_ASC_NODE" => 10,
    "ARG_OF_PERICENTER" => 11,
    "MEAN_ANOMALY" => 12,
    "BSTAR" => 0,
    "NORAD_CAT_ID" => 999_999_999,
    "MEAN_MOTION_DOT" => 0,
    "MEAN_MOTION_DDOT" => 0
  }
  defp read(map), do: Omm.decode_gp_json(JSON.encode!([map]))

  test "typed JSON preserves absent fields and records implied values" do
    assert {:ok, [ok: msg]} =
             read(Map.merge(@record, %{"OBJECT_ID" => nil, "CLASSIFICATION_TYPE" => nil}))

    assert msg.header.version == nil

    assert msg.implied == %{
             "REF_FRAME" => "TEME",
             "CENTER_NAME" => "EARTH",
             "MEAN_ELEMENT_THEORY" => "SGP4",
             "TIME_SYSTEM" => "UTC"
           }

    assert Enum.map(msg.deviations, & &1.keyword) == ~w(OBJECT_NAME OBJECT_ID)
    [seg] = msg.segments
    assert seg.blocks.tle["BSTAR"] === 0.0
    refute Map.has_key?(seg.blocks.tle, "CLASSIFICATION_TYPE")
    assert {:error, _} = Omm.encode(msg)

    for k <- Map.keys(@record), m <- [Map.delete(@record, k), Map.put(@record, k, nil)] do
      assert {:ok, [error: %{reason: :missing_keyword, keyword: ^k}]} = read(m)
    end
  end

  test "strict JSON shape, key set, types and duplicate detection" do
    for input <- ["[]", "[1]", "[[]]", "null", "{}", "[{}] junk", "[", <<255>>] do
      assert {:error, %{reason: :invalid_json}} = Omm.decode_gp_json(input)
    end

    for {k, v, reason} <- [
          {"OBJECT_NAME", 42, :expected_string},
          {"OBJECT_ID", "", :empty_value},
          {"BSTAR", false, :expected_number},
          {"BSTAR", %{}, :expected_number},
          {"BSTAR", [], :expected_number},
          {"BSTAR", "0", :expected_number},
          {"NORAD_CAT_ID", 5.0, :expected_integer},
          {"NORAD_CAT_ID", 1_000_000_000, :invalid_value},
          {"EPHEMERIS_TYPE", -1, :invalid_value},
          {"EPOCH", "x", :invalid_epoch},
          {"CENTER_NAME", "EARTH", :unknown_keyword},
          {"UNKNOWN", 0, :unknown_keyword}
        ] do
      assert {:ok, [error: %{keyword: ^k, reason: ^reason}]} = read(Map.put(@record, k, v))
    end

    assert {:ok, [error: %{reason: :duplicate_keyword, keyword: "BSTAR"}]} =
             Omm.decode_gp_json(~s([{"BSTAR":0,"BSTAR":1}]))
  end
end
