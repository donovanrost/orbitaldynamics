Code.require_file("../dev/cdm_examples.exs", __DIR__)

defmodule Orbital.Ccsds.CdmTest do
  use ExUnit.Case, async: true
  alias Orbital.Ccsds
  alias Orbital.Ccsds.{Cdm, ParseError}

  @examples ~w(b1c2-1.kvn b1c2-2.kvn b1c2-3.kvn b1c2-4.xml p11-1.kvn p11-2.kvn p11-3.kvn p11-4.xml)
  for name <- @examples do
    test "published example #{name} and independent SI reference" do
      name = unquote(name)
      raw = CdmExamples.printed(name)
      bytes = CdmExamples.repaired(name)

      if bytes != raw do
        assert {:error, %ParseError{line: line}} = Cdm.decode(raw)
        assert is_integer(line)
      end

      assert {:ok, msg} = Ccsds.decode(bytes)
      assert {:ok, ^msg} = Cdm.decode(bytes)
      assert_wire_fields(bytes, msg)
      # The draft XML uses the same numerical states and RTN covariance as the
      # Blue Book XML. Orekit only understands the older XML wrapper names.
      oracle = if name == "p11-4.xml", do: "b1c2-4.xml", else: name

      reference =
        Path.join([__DIR__, "fixtures/cdm/orekit", oracle <> ".json"])
        |> File.read!()
        |> JSON.decode!()

      assert msg.relative["TCA"] == reference["tca"]
      assert msg.relative["MISS_DISTANCE"] == reference["miss_m"]

      for {obj, truth} <- Enum.zip(Tuple.to_list(msg.objects), reference["objects"]) do
        assert_close(
          Enum.map(Tuple.to_list(obj.state), &(&1 * 1000)),
          truth["position_m"] ++ truth["velocity_m_s"]
        )

        assert_close(Tuple.to_list(obj.covariance.values), truth["rtn"])

        if truth["alternate"],
          do: assert_close(Tuple.to_list(obj.alt_covariance.values), truth["alternate"])
      end
    end
  end

  # Independently extract the scalar fields from the printed example. Compare
  # both objects separately so equal keyword names cannot mask a swapped value.
  defp assert_wire_fields(bytes, msg) do
    fields =
      if String.starts_with?(bytes, "<") do
        for [_, key, val] <- Regex.scan(~r/<([A-Z][A-Z_0-9]*)(?: [^>]*)?>([^<]*)<\/\1>/, bytes),
            do: {key, String.trim(val)}
      else
        for line <- String.split(bytes, "\n"),
            not String.starts_with?(line, "COMMENT"),
            [key, val] <- [:binary.split(line, "=")] do
          {String.trim(key), val |> :binary.split("[") |> hd() |> String.trim()}
        end
      end

    {common, objects} = Enum.split_while(fields, fn {k, _} -> k != "OBJECT" end)
    common = Map.new(common)
    for {key, value} <- msg.relative, do: assert_wire_value(value, Map.fetch!(common, key))

    for {atom, value} <- Map.from_struct(msg.header),
        atom not in [:version, :comments],
        value != nil,
        do: assert(Map.fetch!(common, atom |> Atom.to_string() |> String.upcase()) == value)

    [first | rest] = objects
    {first_fields, second_fields} = Enum.split_while(rest, fn {k, _} -> k != "OBJECT" end)

    for {fields, obj} <-
          Enum.zip([[first | first_fields], second_fields], Tuple.to_list(msg.objects)) do
      decoded =
        Enum.reduce(
          [obj.metadata, obj.od, obj.additional, obj.covariance_metadata],
          %{},
          &Map.merge/2
        )

      for {key, text} <- fields,
          key != "COMMENT" and key not in ~w(X Y Z X_DOT Y_DOT Z_DOT CSIG3EIGVEC3) and
            not Regex.match?(~r/^C(?:R|T|N|X|Y|Z|DRG|SRP|THR)(?:DOT)?_/, key) do
        assert_wire_value(Map.fetch!(decoded, key), text)
      end
    end
  end

  defp assert_wire_value(value, text) when is_binary(value), do: assert(value == text)

  defp assert_wire_value(value, text) when is_integer(value),
    do: assert(value == String.to_integer(text))

  defp assert_wire_value(value, text) when is_float(value),
    do: assert({value, ""} == Float.parse(text))

  defp assert_wire_value(tuple, text) when is_tuple(tuple) do
    parts = String.split(text)
    assert length(parts) == tuple_size(tuple)
    for {v, t} <- Enum.zip(Tuple.to_list(tuple), parts), do: assert_wire_value(v, t)
  end

  defp assert_close(actual, expected) do
    assert length(actual) == length(expected)
    for {a, b} <- Enum.zip(actual, expected), do: assert(abs(a - b) <= abs(b) * 8.9e-16)
  end

  test "screening inputs retain originator values, native units, order, and identity namespace" do
    bytes =
      CdmExamples.repaired("b1c2-2.kvn")
      |> String.replace("JSPOC", "ExampleOrg")
      |> String.replace("12345", "00A45")
      |> String.replace("EME2000", "ITRF")
      |> String.replace(~r/(MANEUVERABLE +)= YES/, "\\1= N/A")
      |> String.replace("EUMETSAT", "https://example.org/operator")
      |> String.replace("COMMENT Object1 State Vector", "COMMENT Radius = 5 [m]")

    assert {:ok, msg} = Cdm.decode(bytes)
    assert msg.header.originator == "ExampleOrg"
    assert {:ok, %Orbital.Foundation.Epoch{}} = Cdm.tca(msg)
    assert Cdm.relative_position(msg) == {27.4, -70.2, 711.8}
    assert Cdm.relative_velocity(msg) == {-7.2, -14692.0, -1437.2}
    {first, second} = msg.objects
    assert first.metadata["OBJECT_DESIGNATOR"] == "00A45"
    assert first.metadata["CATALOG_NAME"] == "SATCAT"
    assert first.metadata["OPERATOR_ORGANIZATION"] == "https://example.org/operator"
    assert first.metadata["MANEUVERABLE"] == "N/A"
    assert {:ok, _} = Cdm.frame(first)
    assert first.comments.state == ["Radius = 5 [m]"]
    assert {first.additional["AREA_PC"], second.additional["AREA_PC"]} == {5.2, 0.9}
    for obj <- [first, second], do: assert(Cdm.covariance_dimension(obj.covariance) == 8)
    assert msg.relative["COLLISION_PROBABILITY"] == 4.835e-5
    assert msg.relative["COLLISION_PROBABILITY_METHOD"] == "FOSTER-1992"
    assert {:ok, minimal} = Cdm.decode(CdmExamples.repaired("b1c2-1.kvn"))
    assert is_nil(Cdm.relative_position(minimal))
  end

  test "both ninth rows retain their own drag, SRP and thrust values" do
    base = CdmExamples.repaired("p11-3.kvn")
    # Insert immediately after the final base term of each first-object matrix.
    bytes =
      Regex.replace(
        ~r/^(CNDOT_NDOT[^\n]*\n)/m,
        base,
        "\\1" <> extension(~w(R T N RDOT TDOT NDOT), 100),
        global: false
      )

    bytes =
      Regex.replace(
        ~r/^(CZDOT_ZDOT[^\n]*\n)/m,
        bytes,
        "\\1" <> extension(~w(X Y Z XDOT YDOT ZDOT), 500),
        global: false
      )

    assert {:ok, msg} = Cdm.decode(bytes <> "USER_DEFINED_NETWORK = alpha\n")
    {one, two} = msg.objects
    assert Cdm.covariance_dimension(one.covariance) == 9
    assert Cdm.covariance_dimension(one.alt_covariance) == 9

    for i <- 21..44 do
      assert elem(one.covariance.values, i) == i + 100
      assert elem(one.alt_covariance.values, i) == i + 500
    end

    assert two.alt_covariance.kind == :sigma_eigenvectors
    assert tuple_size(two.alt_covariance.values) == 12
    assert msg.relative["COLLISION_PERCENTILE"] == {20, 50, 80}
    assert msg.relative["COLLISION_PROBABILITY"] == {3.2e-7, 5.7e-7, 2.8e-6}
    assert msg.user_defined == [{"NETWORK", "alpha"}]
    assert tuple_size(two.covariance_metadata["DCP_SENSITIVITY_VECTOR_POSITION"]) == 3
  end

  defp extension(base, offset) do
    axes = base ++ ~w(DRG SRP THR)

    for i <- 6..8, j <- 0..i, into: "" do
      unit =
        cond do
          i == 8 and j == 8 -> "m**2/s**4"
          i == 8 and j >= 6 -> "m**3/(kg*s**2)"
          i == 8 and j >= 3 -> "m**2/s**3"
          i == 8 -> "m**2/s**2"
          j >= 6 -> "m**4/kg**2"
          j >= 3 -> "m**3/(kg*s)"
          true -> "m**3/kg"
        end

      "C#{Enum.at(axes, i)}_#{Enum.at(axes, j)} = #{div(i * (i + 1), 2) + j + offset} [#{unit}]\n"
    end
  end

  test "KVN reports located grammar, shape, unit and range errors" do
    base = CdmExamples.repaired("b1c2-2.kvn")
    draft = CdmExamples.repaired("p11-3.kvn")

    for {bytes, key} <- [
          {String.replace(base, "1.0\n", "3.0\n", global: false), "CCSDS_CDM_VERS"},
          {String.replace(base, "MESSAGE_FOR", "MESSAGE_ID"), "MESSAGE_ID"},
          {String.replace(base, "ORIGINATOR", "CONJUNCTION_ID"), "CONJUNCTION_ID"},
          {Regex.replace(~r/^(MISS_DISTANCE[^\n]+?) +\[m\]/m, base, "\\1"), "MISS_DISTANCE"},
          {String.replace(base, "[m/s]", "[km/s]"), "RELATIVE_SPEED"},
          {String.replace(base, "4.835E-05", "1.1"), "COLLISION_PROBABILITY"},
          {String.replace(base, "4.835E-05", "NaN"), "COLLISION_PROBABILITY"},
          {String.replace(base, "EME2000", "ITRF", global: false), "REF_FRAME"},
          {Regex.replace(~r/^CDRG_DRG[^\n]*\n/m, base, ""), "CDRG_DRG"},
          {Regex.replace(~r/^CDRG_[^\n]*\n/m, base, ""), "CDRG_R"},
          {Regex.replace(~r/^OBJECT\s+= OBJECT2.*\z/ms, base, ""), "OBJECT2"},
          {Regex.replace(~r/^ALT_COV_REF_FRAME[^\n]*\n/m, draft, ""), "ALT_COV_REF_FRAME"},
          {Regex.replace(~r/^CSIG3EIGVEC3[^\n]*/m, draft, "CSIG3EIGVEC3 = 1.0"), "CSIG3EIGVEC3"},
          {String.replace(base, "CREATION_DATE", "\tCREATION_DATE"), "CREATION_DATE"}
        ] do
      assert {:error, %ParseError{line: line, keyword: ^key}} = Cdm.decode(bytes), key
      assert is_integer(line)
    end
  end

  test "draft physical inputs, XML alternate covariance and message extensions" do
    base = CdmExamples.repaired("p11-4.xml")
    # Reuse the published RTN numbers in a synthetic Cartesian covariance.
    [_, matrix] = Regex.run(~r/<covarianceMatrixRTN>(.*?)<\/covarianceMatrixRTN>/s, base)

    xyz =
      Regex.replace(~r/(<\/?C)(R|T|N)(DOT)?_(R|T|N)(DOT)?/, matrix, fn _,
                                                                       start,
                                                                       row,
                                                                       rv,
                                                                       col,
                                                                       cv ->
        axes = %{"R" => "X", "T" => "Y", "N" => "Z"}
        start <> axes[row] <> rv <> "_" <> axes[col] <> cv
      end)

    base =
      base
      |> String.replace(
        "</REF_FRAME>",
        "</REF_FRAME><ALT_COV_TYPE>XYZ</ALT_COV_TYPE><ALT_COV_REF_FRAME>GCRF</ALT_COV_REF_FRAME>",
        global: false
      )
      |> String.replace(
        "</covarianceMatrixRTN>",
        "</covarianceMatrixRTN><covarianceMatrixXYZ>" <> xyz <> "</covarianceMatrixXYZ>",
        global: false
      )
      |> String.replace("<CD_AREA_OVER_MASS", "<HBR units=\"m\">4</HBR><CD_AREA_OVER_MASS",
        global: false
      )
      |> String.replace(
        "</body>",
        "<userDefinedParameters><USER_DEFINED parameter=\"PARTNER\">Example</USER_DEFINED></userDefinedParameters></body>"
      )

    assert {:ok, msg} = Cdm.decode(base)
    first = elem(msg.objects, 0)
    assert first.additional["HBR"] == 4.0
    assert first.alt_covariance.values == first.covariance.values
    assert first.alt_covariance.frame == "GCRF"
    assert msg.user_defined == [{"PARTNER", "Example"}]
    assert {:error, %ParseError{}} = Cdm.decode(String.replace(base, xyz, ""))

    assert {:error, %ParseError{}} =
             Cdm.decode(String.replace(base, "<HBR units=\"m\">", "<HBR>"))
  end

  test "KVN line endings, padding, precision and block comments" do
    base = CdmExamples.repaired("b1c2-1.kvn")

    for ending <- ["\r", "\n", "\r\n", "\n\r"] do
      assert {:ok, _} = Cdm.decode(String.replace(base, "\n", ending))
    end

    assert {:error, %ParseError{line: 2, reason: :invalid_line}} =
             Cdm.decode(
               String.replace(
                 base,
                 "CREATION_DATE",
                 String.duplicate(" ", 255) <> "CREATION_DATE"
               )
             )

    assert {:error, %ParseError{reason: :unexpected_comment}} =
             Cdm.decode(String.replace(base, "CT_R", "COMMENT internal\nCT_R", global: false))

    assert {:ok, msg} =
             Cdm.decode(
               String.replace(base, "CREATION_DATE", "COMMENT  preserve  spaces  \nCREATION_DATE")
             )

    assert msg.header.comments == [" preserve  spaces  "]
  end

  test "identifier grammar and empty comments follow the declared edition" do
    base = CdmExamples.repaired("b1c2-1.kvn")

    for originator <- ["ESA SST", "ESA  SST"] do
      bytes =
        base
        |> String.replace("JSPOC", originator)
        |> String.replace("CREATION_DATE", "COMMENT\nCOMMENT \nCREATION_DATE")

      assert {:ok, msg} = Cdm.decode(bytes)
      assert msg.header.originator == originator
      assert msg.header.comments == ["", ""]
    end

    for valid <- ["UNKNOWN", "2023-001A", "2023-001AB", "2023-001ABC"] do
      assert {:ok, _} = Cdm.decode(String.replace(base, "1997-030E", valid))
    end

    for invalid <- ["1001", "2023-001", "2023-001a", "2023-001ABCD"] do
      bytes = String.replace(base, "1997-030E", invalid)

      assert {:error,
              %ParseError{line: 11, keyword: "INTERNATIONAL_DESIGNATOR", reason: :invalid_value}} =
               Cdm.decode(bytes)

      assert {:ok, _} = Cdm.decode(String.replace(bytes, "= 1.0\n", "= 2.0\n", global: false))
    end
  end

  test "KVN reports the first out-of-order field within and across sections" do
    lines = CdmExamples.repaired("b1c2-2.kvn") |> String.split("\n")
    tca = Enum.find_index(lines, &String.starts_with?(&1, "TCA "))
    od = Enum.find_index(lines, &String.starts_with?(&1, "TIME_LASTOB_START "))
    object = Enum.find_index(lines, &String.starts_with?(&1, "OBJECT "))

    swapped =
      lines
      |> List.replace_at(tca, Enum.at(lines, tca + 1))
      |> List.replace_at(tca + 1, Enum.at(lines, tca))

    cases = [
      {swapped, tca + 2, "TCA"},
      {List.insert_at(lines, od, "X = 1 [km]"), od + 2, "TIME_LASTOB_START"},
      {List.insert_at(lines, object + 1, "MISS_DISTANCE = 1 [m]"), object + 2, "MISS_DISTANCE"}
    ]

    for {mutated, line, key} <- cases do
      assert {:error, %ParseError{line: ^line, keyword: ^key, reason: :unexpected_order}} =
               Cdm.decode(Enum.join(mutated, "\n"))
    end
  end

  test "both XML profiles participate in mixed NDM collections and retain wrapper comments" do
    [one, two] =
      for name <- ~w(b1c2-4.xml p11-4.xml),
          do: CdmExamples.repaired(name) |> String.replace(~r/^<\?xml.*?\?>/, "")

    omm =
      File.read!(Path.join(__DIR__, "fixtures/g10.xml")) |> String.replace(~r/^<\?xml.*?\?>/, "")

    assert {:ok, %Orbital.Ccsds.Ndm{messages: [%Cdm{} = msg, %Ccsds.Omm{}, %Cdm{}]}} =
             Ccsds.decode_ndm("<ndm>" <> one <> omm <> two <> "</ndm>")

    assert elem(msg.objects, 1).comments.data == ["Object2 Data"]

    assert {:ok, _} =
             Cdm.decode(String.replace(one, "MISS_DISTANCE units=\"m\"", "MISS_DISTANCE"))

    for bad <- [
          String.replace(one, "X units=\"km\"", "X"),
          String.replace(one, "<stateVector>", "<odParameters>"),
          String.replace(one, "<COVARIANCE_METHOD>CALCULATED", "<COVARIANCE_METHOD>INVALID"),
          String.replace(one, "<RELATIVE_POSITION_R", "<UNKNOWN")
        ] do
      assert {:error, %ParseError{line: l}} = Cdm.decode(bad)
      assert is_integer(l)
    end
  end
end

defmodule Orbital.Ccsds.CdmProducerTest do
  use ExUnit.Case, async: true
  alias Orbital.Ccsds
  alias Orbital.Ccsds.Cdm

  defp replace(:kvn, key, token, unit) do
    suffix = if unit, do: " [#{unit}]", else: ""

    Regex.replace(
      ~r/^#{key} +?=.*$/m,
      CdmExamples.repaired("b1c2-2.kvn"),
      "#{key} = #{token}#{suffix}",
      global: false
    )
  end

  defp replace(:xml, key, token, unit) do
    attr = if unit, do: ~s( units="#{unit}"), else: ""

    Regex.replace(
      ~r/<#{key}[ >].*?<\/#{key}>/,
      CdmExamples.repaired("b1c2-4.xml"),
      "<#{key}#{attr}>\n#{token}</#{key}>",
      global: false
    )
  end

  test "both readers retain located source tokens and apply only the selected interpretation" do
    for format <- [:kvn, :xml],
        {key, token, unit, kind, action} <- [
          {"RELATIVE_VELOCITY_R", "-9.000", "m", :velocity_unit_label,
           :unit_relabelled_direction_unverified},
          {"OBS_USED", "NaN", nil, :nan_placeholder, :absent},
          {"ACTUAL_OD_SPAN", "NaN", "d", :nan_placeholder, :absent},
          {"INTERNATIONAL_DESIGNATOR", "12345", nil, :designator_grammar, :unknown},
          {"INTERNATIONAL_DESIGNATOR", "NONE", nil, :designator_grammar, :unknown},
          {"INTERNATIONAL_DESIGNATOR", "NaN", nil, :designator_grammar, :unknown},
          {"CD_AREA_OVER_MASS", "-0.048677", "m**2/kg", :negative_solved_for, :kept_signed},
          {"SEDR", "-1.0E-06", "W/kg", :negative_solved_for, :kept_signed}
        ] do
      bytes = replace(format, key, token, unit)
      assert {:error, %{line: line, keyword: ^key}} = Cdm.decode(bytes)
      assert {:error, _} = Ccsds.decode(bytes)
      assert {:ok, msg} = Cdm.decode(bytes, profile: :producer)
      assert {:ok, ^msg} = Ccsds.decode(bytes, cdm_profile: :producer)

      assert [
               %{
                 line: ^line,
                 keyword: ^key,
                 supplied: ^token,
                 supplied_unit: ^unit,
                 kind: ^kind,
                 interpretation: ^action
               } = d
             ] = msg.deviations

      assert Enum.at(String.split(bytes, "\n"), line - 1) =~ key
      assert d.object == if(kind == :velocity_unit_label, do: nil, else: 1)
      {obj, _} = msg.objects

      case kind do
        :velocity_unit_label ->
          assert d.interpreted_unit == "m/s"
          assert msg.relative[key] == -9.0
          assert msg.relative["RELATIVE_SPEED"] == 14762.0

        :nan_placeholder ->
          refute Map.has_key?(obj.od, key)

        :designator_grammar ->
          assert obj.metadata[key] == "UNKNOWN"

        :negative_solved_for ->
          assert obj.additional[key] == String.to_float(token)
      end
    end
  end

  test "only the bare KVN percent bracket is recoverable" do
    bytes = replace(:kvn, "RESIDUALS_ACCEPTED", "85.40 [", nil)
    assert {:error, %{reason: :invalid_unit}} = Cdm.decode(bytes)

    assert {:ok,
            %{
              objects: {a, _},
              deviations: [
                %{
                  kind: :truncated_unit,
                  supplied: "85.40",
                  supplied_unit: "[",
                  interpreted_unit: "%",
                  interpretation: :table_unit
                }
              ]
            }} = Cdm.decode(bytes, profile: :producer)

    assert a.od["RESIDUALS_ACCEPTED"] == 85.4

    for bad <- ["101 [", "85.4[", "85.4 [%", "NaN ["] do
      assert {:error, _} = Cdm.decode(String.replace(bytes, "85.40 [", bad), profile: :producer)
    end
  end

  test "placeholders are present for ordering and duplicate checks" do
    bytes = replace(:kvn, "OBS_USED", "NaN", nil)

    for {line, reason} <- [
          {"OBS_USED = 1", :duplicate_keyword},
          {"OBS_AVAILABLE = 1", :duplicate_keyword}
        ] do
      assert {:error, %{reason: ^reason}} =
               Cdm.decode(String.replace(bytes, "OBS_USED = NaN", "OBS_USED = NaN\n" <> line),
                 profile: :producer
               )
    end
  end

  test "a placeholder still advances the field order" do
    bytes =
      replace(:kvn, "OBS_USED", "NaN", nil)
      |> String.replace(~r/^OBS_AVAILABLE .*\n/m, "")
      |> String.replace("OBS_USED = NaN", "OBS_USED = NaN\nOBS_AVAILABLE = 1")

    assert {:error, %{reason: :unexpected_order, keyword: "OBS_AVAILABLE"}} =
             Cdm.decode(bytes, profile: :producer)
  end

  test "draft HBR and coupled vector components cannot be placeholders" do
    xml = CdmExamples.repaired("p11-4.xml")
    kvn = CdmExamples.repaired("p11-2.kvn")

    for bytes <- [
          String.replace(
            xml,
            "<CD_AREA_OVER_MASS",
            ~s(<HBR units="m">NaN</HBR><CD_AREA_OVER_MASS)
          ),
          String.replace(kvn, ~r/^CD_AREA_OVER_MASS/m, "HBR = NaN [m]\nCD_AREA_OVER_MASS")
        ] do
      assert {:error, %{keyword: "HBR", reason: :invalid_number}} =
               Cdm.decode(bytes, profile: :producer)
    end

    assert {:error, %{keyword: "RELATIVE_VELOCITY_R"}} =
             Cdm.decode(String.replace(xml, ">-7.2<", ">NaN<"), profile: :producer)
  end

  test "unlisted violations remain errors in both encodings" do
    for format <- [:kvn, :xml],
        {key, token, unit} <- [
          {"X", "NaN", "km"},
          {"CR_R", "NaN", "m**2"},
          {"MISS_DISTANCE", "NaN", "m"},
          {"COLLISION_PROBABILITY", "NaN", nil},
          {"RELATIVE_SPEED", "1", "m"},
          {"RELATIVE_POSITION_T", "2", "m/s"},
          {"CR_AREA_OVER_MASS", "-1", "m**2/kg"},
          {"AREA_PC", "-1", "m**2"},
          {"SEDR", "NaN", "m"},
          {"OBS_USED", "nan", nil},
          {"INTERNATIONAL_DESIGNATOR", "54321", nil},
          {"INTERNATIONAL_DESIGNATOR", "garbage", nil},
          {"WEIGHTED_RMS", "Inf", nil},
          {"CD_AREA_OVER_MASS", "INF", "m**2/kg"}
        ] do
      assert {:error, %{keyword: ^key}} =
               Cdm.decode(replace(format, key, token, unit), profile: :producer)
    end
  end

  test "collection configuration resets evidence and rejects invalid profiles" do
    bad = replace(:xml, "OBS_USED", "NaN", nil)
    clean = CdmExamples.repaired("b1c2-4.xml")
    body = fn bytes -> Regex.replace(~r/^<\?xml.*?\?>/, bytes, "") end
    omm = File.read!(Path.join(__DIR__, "fixtures/g10.xml"))
    ndm = "<ndm>" <> body.(bad) <> body.(omm) <> body.(clean) <> "</ndm>"
    assert {:error, _} = Ccsds.decode_ndm(ndm)

    assert {:ok,
            %Orbital.Ccsds.Ndm{messages: [%{deviations: [d]}, %Ccsds.Omm{}, %{deviations: []}]}} =
             Ccsds.decode_ndm(ndm, cdm_profile: :producer)

    assert d.line ==
             Enum.find_index(String.split(ndm, "\n"), &String.contains?(&1, "<OBS_USED>")) + 1

    assert {:error, %{reason: :invalid_option}} = Ccsds.decode_ndm(ndm, cdm_profile: :other)
    assert {:error, %{reason: :invalid_option}} = Cdm.decode(clean, profile: :other)
    assert {:error, %{reason: :invalid_option}} = Cdm.decode(clean, unknown: true)
    assert Cdm.decode(clean, profile: :strict) == Cdm.decode(clean)
  end
end
