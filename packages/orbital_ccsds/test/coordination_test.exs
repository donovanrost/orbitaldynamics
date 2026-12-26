defmodule Orbital.Ccsds.CoordinationTest do
  use ExUnit.Case, async: true
  alias Orbital.Ccsds.{Cdm, ParseError}
  alias Orbital.Ccsds.Cdm.Coordination, as: Reader
  alias Orbital.Foundation.Vector3, as: V

  defp fixture(name), do: File.read!(Path.join([__DIR__, "fixtures/coordination", name]))
  defp row, do: hd(JSON.decode!(fixture("fixed.json"))["tracssCdms"])
  defp bytes, do: JSON.encode!(row())
  defp chunks(data), do: for(<<b <- data>>, do: <<b>>)
  defp expected(name), do: JSON.decode!(fixture(name <> ".expected.json"))

  defp object(
         %Cdm.Object{
           alt_covariance: nil,
           covariance: %Cdm.Covariance{frame: "RTN", kind: :lower_triangular, values: cov}
         } = o
       ) do
    metadata =
      Map.new(o.covariance_metadata, fn {k, v} ->
        {k, if(is_tuple(v), do: Tuple.to_list(v), else: v)}
      end)

    %{
      "comments" => Map.new(o.comments, fn {k, v} -> {Atom.to_string(k), v} end),
      "metadata" => o.metadata,
      "od" => o.od,
      "additional" => o.additional,
      "state" => Tuple.to_list(o.state),
      "covariance" => Tuple.to_list(cov),
      "covariance_metadata" => metadata
    }
  end

  defp model(
         %Cdm{
           objects: {a, b},
           deviations: [],
           relative_comments: [],
           user_comments: [],
           header: %{comments: []}
         } = m
       ) do
    h =
      m.header
      |> Map.from_struct()
      |> Map.delete(:comments)
      |> Map.new(fn {k, v} -> {Atom.to_string(k), v} end)

    %{
      "header" => h,
      "relative" => m.relative,
      "objects" => [object(a), object(b)],
      "user_defined" => Enum.map(m.user_defined, &Tuple.to_list/1)
    }
  end

  test "every field matches the independent reference, with only the published differences" do
    assert {:ok, fixed} = Reader.decode(fixture("fixed.json"))
    assert model(fixed) === expected("fixed")
    assert {:ok, ^fixed} = Reader.decode(fixture("derived.csv"), format: :csv)
    assert {:ok, ^fixed} = Reader.decode(fixture("derived.kvn"), format: :kvn)
    assert {:ok, inertial} = Reader.decode(fixture("inertial.json"))
    {a, b} = fixed.objects
    frame = fn obj -> put_in(obj.metadata["REF_FRAME"], "EME2000") end
    assert inertial === %{fixed | objects: {frame.(a), frame.(b)}}
    assert {:ok, xml} = Reader.decode(fixture("example.xml"), format: :xml)
    assert model(xml) === expected("xml")

    a = %{
      a
      | comments: %{state: ["Object1 State Vector"]},
        metadata:
          Map.drop(
            a.metadata,
            ~w(ORBIT_CENTER GRAVITY_MODEL ATMOSPHERIC_MODEL N_BODY_PERTURBATIONS SOLAR_RAD_PRESSURE EARTH_TIDES INTRACK_THRUST)
          )
    }

    b = %{
      b
      | metadata: Map.drop(b.metadata, ~w(OPS_STATUS ORBIT_CENTER)),
        additional: Map.drop(b.additional, ~w(MASS HBR)),
        covariance_metadata:
          Map.put(b.covariance_metadata, "SCREENING_DATA_SOURCE", "DOD HAC STATE VECTOR")
    }

    assert xml === %{
             fixed
             | objects: {a, b},
               relative:
                 Map.drop(fixed.relative, ~w(COLLISION_MAX_PROBABILITY COLLISION_MAX_PC_METHOD))
           }

    assert {:error, %ParseError{reason: :missing_keyword, keyword: "SCREEN_ENTRY_TIME"}} =
             Cdm.encode(fixed)
  end

  defp inertial({x, y, z, vx, vy, vz}) do
    r = {x, y, z}
    {r, V.add({vx, vy, vz}, V.cross({0, 0, 7.292115e-5}, r))}
  end

  defp unit(v), do: V.scale(v, 1 / V.norm(v))

  test "ITRF states close against the relative RTN geometry" do
    {:ok, %{objects: {a, b}} = m} = Reader.decode(bytes())
    {r, v} = inertial(a.state)
    {s, w} = inertial(b.state)
    radial = unit(r)
    normal = unit(V.cross(r, v))
    axes = [radial, V.cross(normal, radial), normal]

    for {delta, components, key} <- [
          {V.subtract(s, r), Cdm.relative_position(m), "MISS_DISTANCE"},
          {V.subtract(w, v), Cdm.relative_velocity(m), "RELATIVE_SPEED"}
        ] do
      assert_in_delta V.norm(delta) * 1000, m.relative[key], 1

      for {axis, x} <- Enum.zip(axes, Tuple.to_list(components)),
          do: assert_in_delta(V.dot(delta, axis) * 1000, x, 1)
    end
  end

  test "JSON framing and recovery survive arbitrary chunk boundaries" do
    data = bytes()
    assert {:ok, m} = Reader.decode(data)

    for body <- [
          data <> data,
          data <> "\r\n" <> data,
          "[" <> data <> "," <> data <> "]",
          ~s({"tracssCdms":[#{data},#{data}]})
        ] do
      assert [{:ok, ^m}, {:ok, ^m}] = Enum.to_list(Reader.stream(chunks(body)))
      error(Reader.decode(body), :multiple_messages, "CDM", 2, nil)
    end

    for i <- 0..byte_size("[{},{}]") do
      <<a::binary-size(^i), b::binary>> = "[{},{}]"

      assert [{:error, %{member: 1}}, {:error, %{member: 2}}] =
               Enum.to_list(Reader.stream([a, b]))
    end

    assert {:ok, [{:ok, ^m}, {:error, %{member: 2, keyword: "BAD"}}, {:ok, ^m}]} =
             Reader.reduce([data, ~s({"BAD":""}), data], [], &[&1 | &2])

    assert [{:ok, ^m}] = Reader.stream(["[" <> data <> ",", data <> "]"]) |> Enum.take(1)
    error(Reader.decode("[]"), :missing_message, "CDM", 1, nil)

    for bad <- ["[", "[1]", "{}x", "[]{}", ~s({"tracssCdms":[],"extra":""})] do
      assert {:error, %ParseError{reason: :invalid_json}} =
               Reader.reduce([bad], 0, fn _, n -> n + 1 end)
    end
  end

  defp error(result, reason, key, member, line) do
    assert {:error, %ParseError{reason: ^reason, keyword: ^key, member: ^member, line: ^line}} =
             result
  end

  test "source keywords survive mapping, including units and missing object data" do
    for {k, v, r} <- [
          {"SAT1_BAD", "", :unknown_keyword},
          {"SAT2_RELATIVE_POSITION_R", "1", :superseded_profile_keyword},
          {"SAT1_OBJECT", "OBJECT 2", :invalid_value},
          {"SAT2_X_UNIT", "m", :invalid_unit},
          {"SAT1_X", 123, :expected_string},
          {"SAT1_REF_FRAME", "GCRF", :invalid_value},
          {"SAT2_REF_FRAME", "EME2000", :frame_mismatch},
          {"TRACSS_CDM_VERS", "2.1", :unsupported_version},
          {"TRACSS_CDM_VERS", "", :missing_keyword},
          {"CCSDS_CDM_VERS", "2.0", :unknown_keyword},
          {"SAT2_OBJECT_NAME", "", :missing_keyword},
          {"TCA", "yesterday", :invalid_epoch},
          {"SAT1_MASS", "-1", :invalid_value},
          {"SCREEN_VOLUME_X_UNIT", "m", :invalid_unit},
          {"MAHALANOBIS_DISTANCE_UNIT", "km", :invalid_unit}
        ] do
      error(Reader.decode(JSON.encode!(Map.put(row(), k, v))), r, k, 1, nil)
    end

    for k <- ["SAT2_X", "SAT1_CT_R"] do
      error(Reader.decode(JSON.encode!(Map.delete(row(), k))), :orphan_unit, k <> "_UNIT", 1, nil)

      error(
        Reader.decode(JSON.encode!(Map.drop(row(), [k, k <> "_UNIT"]))),
        :missing_keyword,
        k,
        1,
        nil
      )
    end

    error(Reader.decode(~s({"SAT1_X":"","SAT1_X":"1"})), :duplicate_keyword, "SAT1_X", 1, nil)

    error(
      Reader.decode(~s({"CORRELATION_ID":"1","USER_DEFINED_CORRELATION_ID":"2"})),
      :conflicting_keyword,
      "USER_DEFINED_CORRELATION_ID",
      1,
      nil
    )

    assert {:ok, m} = Reader.decode(JSON.encode!(Map.put(row(), "CORRELATION_ID", "34772645")))
    assert Enum.count(m.user_defined, fn {k, _} -> k == "CORRELATION_ID" end) == 1
  end

  test "decimal screen scaling, ordinal UTC, aliases and absent fields" do
    for {v, x} <- [
          {"12", 12000.0},
          {"0.4", 400.0},
          {"1.25E-1", 125.0},
          {"12.34567", 12345.67},
          {"12.34E-2", 123.4}
        ] do
      data =
        Map.merge(row(), %{
          "SCREEN_VOLUME_X" => v,
          "TCA" => "2025-136T11:08:55.944Z",
          "SAT2_MANEUVERABLE" => "n/a",
          "SAT1_MASS" => "",
          "SAT1_MASS_UNIT" => ""
        })

      assert {:ok, m} = Reader.decode(JSON.encode!(data))
      assert m.relative["SCREEN_VOLUME_X"] === x
      refute Map.has_key?(elem(m.objects, 0).additional, "MASS")
      assert elem(m.objects, 1).metadata["MANEUVERABLE"] == "UNKNOWN"
    end
  end

  test "CSV quoting, physical record starts, and recovery" do
    csv =
      fixture("derived.csv")
      |> String.replace("NOAA 20", ~s("NOAA ""20""\nline"))
      |> String.replace("\n", "\r\n")

    assert [{:ok, m}] = Reader.stream(chunks(csv), format: :csv) |> Enum.to_list()
    assert m.header.message_for == "NOAA \"20\"\r\nline"
    assert {:ok, ^m} = Reader.decode(String.trim_trailing(csv), format: :csv)
    [_, row] = String.split(csv, "\r\n", parts: 2)

    assert [{:ok, ^m}, err, {:ok, ^m}] =
             Reader.stream([csv, "x\n", row], format: :csv) |> Enum.to_list()

    error(err, :invalid_row_width, "CSV", 2, 5)
    error(Reader.decode("TCA,TCA\n", format: :csv), :duplicate_keyword, "TCA", 1, 1)
    error(Reader.decode("TCA\n\"open", format: :csv), :invalid_csv, "CSV", 1, 2)

    error(
      Reader.decode(String.replace(fixture("derived.csv"), "ITRF", "EME2000"), format: :csv),
      :invalid_value,
      "SAT1_REF_FRAME",
      1,
      2
    )
  end

  test "XML units, wrappers and section placement, KVN source lines" do
    xml = fixture("example.xml")
    {:ok, m} = Reader.decode(xml, format: :xml)
    assert {:ok, ^m} = Reader.decode("<tracssCdms>" <> xml <> "</tracssCdms>", format: :xml)

    assert {:ok, ^m} =
             Reader.decode(
               String.replace(
                 xml,
                 ~s(SCREEN_VOLUME_X units="m">400),
                 ~s(SCREEN_VOLUME_X units="km">0.4)
               ),
               format: :xml
             )

    line = fn key -> length(String.split(hd(String.split(xml, "<" <> key)), "\n")) end

    error(
      Reader.decode(String.replace(xml, ~s(SCREEN_VOLUME_X units="m"), "SCREEN_VOLUME_X"),
        format: :xml
      ),
      :invalid_unit,
      "SCREEN_VOLUME_X",
      1,
      line.("SCREEN_VOLUME_X")
    )

    error(
      Reader.decode(String.replace(xml, "CONJUNCTION_ID", "TCA"), format: :xml),
      :unexpected_block,
      "TCA",
      1,
      line.("CONJUNCTION_ID")
    )

    error(
      Reader.decode("CCSDS_CDM_VERS = 2.0\nBAD = 1", format: :kvn),
      :unknown_keyword,
      "BAD",
      1,
      2
    )

    error(
      Reader.decode("CCSDS_CDM_VERS = 2.0\nOBJECT = OBJECT2", format: :kvn),
      :invalid_value,
      "OBJECT",
      1,
      2
    )
  end

  test "namespaced service layout and printed XML give identical results" do
    xml = fixture("example.xml")
    {:ok, m} = Reader.decode(xml, format: :xml)

    layout =
      xml
      |> String.replace("<cdm ", ~s(<cdm xmlns="urn:ccsds:schema:ndmxml" ))
      |> String.replace("physicalParameters", "additionalParameters")
      |> then(
        &Regex.replace(
          ~r/(<\/additionalParameters>.*?)(<DENSITY_FORECAST_UNCERTAINTY>.*?<\/DCP_SENSITIVITY_VECTOR_VELOCITY>)/s,
          &1,
          "\\2\\1"
        )
      )
      |> then(
        &Regex.replace(
          ~r/(<userDefinedParameters>.*?<\/userDefinedParameters>)(\s*<\/data>\s*<\/segment>)/s,
          &1,
          "\\2\\1"
        )
      )

    assert {:ok, ^m} = Reader.decode("<tracssCdms>" <> layout <> "</tracssCdms>", format: :xml)

    error(
      Reader.decode(String.replace(xml, ~s(version="2.0"), ""), format: :xml),
      :missing_keyword,
      "version",
      1,
      1
    )
  end
end
