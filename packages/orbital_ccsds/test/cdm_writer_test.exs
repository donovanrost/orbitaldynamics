Code.require_file("../dev/cdm_examples.exs", __DIR__)

defmodule Orbital.Ccsds.CdmWriterTest do
  use ExUnit.Case, async: true
  alias Orbital.Ccsds.{Cdm, ParseError}
  alias Orbital.Ccsds.Cdm.Fields

  defp example(name) do
    {:ok, m} = Cdm.decode(CdmExamples.repaired(name))
    m
  end

  test "chunked collections recover at member boundaries but still check XML syntax" do
    m = example("b1c2-1.kvn")
    {:ok, xml} = Orbital.Ccsds.encode_ndm(%Orbital.Ccsds.Ndm{messages: [m, m]})

    input =
      "\uFEFF" <>
        String.replace(xml, "<cdm ", "<cdm id=\"invalid\"><body/></cdm><cdm ", global: false)

    for chunks <- [[input], for(<<b <- input>>, do: <<b>>)] do
      assert {:ok, [{:ok, ^m}, {:ok, ^m}, {:error, %ParseError{member: 1}}]} =
               Cdm.Collection.reduce(chunks, [], &[&1 | &2])
    end

    assert {:error, %ParseError{}} =
             Cdm.Collection.reduce([String.replace(input, "<body/>", "<body>")], [], &[&1 | &2])
  end

  test "a consumer parse error is not emitted again as a rejected member" do
    {:ok, xml} = Orbital.Ccsds.encode_ndm(%Orbital.Ccsds.Ndm{messages: [example("b1c2-1.kvn")]})

    consumer = fn
      {:ok, _}, _ -> ParseError.fail(:consumer, 1, "consumer")
      {:error, _}, _ -> flunk("consumer called twice")
    end

    assert {:error, %ParseError{reason: :consumer}} = Cdm.Collection.reduce([xml], nil, consumer)
  end

  defp first(%{objects: {a, b}} = m, fun), do: %{m | objects: {fun.(a), b}}

  defp roundtrip(m, format, expected) do
    assert {:ok, io} = Cdm.encode_to_iodata(m, format: format)
    assert is_list(io)
    data = IO.iodata_to_binary(io)
    assert {:ok, ^data} = Cdm.encode(m, format: format)
    assert {:ok, ^expected} = Cdm.decode(data)
    data
  end

  test "both encodings of every repaired example" do
    for name <-
          ~w(b1c2-1.kvn b1c2-2.kvn b1c2-3.kvn b1c2-4.xml p11-1.kvn p11-2.kvn p11-3.kvn p11-4.xml) do
      m = example(name)
      roundtrip(m, :xml, m)

      objects =
        for o <- Tuple.to_list(m.objects) do
          {data, c} = Map.pop(o.comments, :data, [])
          if data == [], do: o, else: %{o | comments: Map.update!(c, :od, &(data ++ &1))}
        end

      roundtrip(m, :kvn, %{m | objects: List.to_tuple(objects)})
    end
  end

  defp full(v, block, values) do
    defaults =
      Map.new(Fields.specs(v, block), fn {key, kind, _} ->
        value =
          case kind do
            :text -> "TEST"
            :epoch -> "2024-001T00:00:00"
            :number -> 1.0
            :integer -> 2
            :probability -> 0.3
            :probabilities when v == "1.0" -> 0.5
            :probabilities -> {0.1, 0.5}
            :percentiles -> {10, 50}
            :vector3 -> {0.0, 1.0, -0.0}
          end

        {key, value}
      end)

    Map.merge(defaults, values)
  end

  test "all table fields, both alternate types, extended parameter rows and user ordering" do
    for {v, file} <- [{"1.0", "b1c2-1.kvn"}, {"2.0", "p11-3.kvn"}], n <- [21, 28, 36, 45] do
      m = example(file)
      draft = v == "2.0"

      h = %{
        m.header
        | message_for: "A & B",
          classification: if(draft, do: "PUBLIC"),
          comments: ["  header "]
      }

      relative =
        full(v, :relative, %{"SCREEN_VOLUME_FRAME" => "RTN", "SCREEN_VOLUME_SHAPE" => "BOX"})

      relative = if draft, do: Map.put(relative, "SCREEN_TYPE", "SHAPE,PC"), else: relative
      t = List.to_tuple(Enum.map(1..n, &(&1 * 1.0)))

      m =
        first(m, fn o ->
          metadata =
            full(v, :metadata, o.metadata)
            |> Map.merge(%{
              "OBJECT_TYPE" => "PAYLOAD",
              "SOLAR_RAD_PRESSURE" => "YES",
              "EARTH_TIDES" => "NO",
              "INTRACK_THRUST" => "NO"
            })

          metadata =
            if draft,
              do:
                Map.merge(metadata, %{
                  "EPHEMERIS_NAME" => "ODM",
                  "OPS_STATUS" => "UNKNOWN",
                  "OBS_BEFORE_NEXT_MESSAGE" => "YES"
                }),
              else: metadata

          alt = if draft, do: %{o.alt_covariance | values: t}

          groups =
            [:metadata, :od, :additional, :state, :rtn] ++
              if(draft, do: [:xyz, :covariance_metadata], else: [])

          %{
            o
            | metadata: metadata,
              od: full(v, :od, %{}),
              additional: full(v, :additional, %{}),
              covariance_metadata: full(v, :covariance_metadata, %{}),
              covariance: %{o.covariance | values: t},
              alt_covariance: alt,
              comments: Map.new(groups, &{&1, ["a & b"]})
          }
        end)

      m = %{m | header: h, relative: relative, relative_comments: ["relative"]}

      m =
        if draft,
          do: %{m | user_defined: [{"Z", "a < b"}, {"A", "x = y"}], user_comments: ["user"]},
          else: m

      xml = roundtrip(m, :xml, m)
      kvn = roundtrip(m, :kvn, m)
      assert kvn =~ " [m**2]"

      if draft do
        assert xml =~
                 ~r/<physicalParameters>.*<covarianceMatrixRTN>.*<covarianceMatrixXYZ>.*<additionalCovariance>.*<covarianceMatrixSig3Eigvec3>.*<userDefinedParameters>/s

        assert xml =~ "-0.0"
      else
        assert kvn =~ ~r/SCREEN_VOLUME_FRAME.*SCREEN_VOLUME_SHAPE/s
      end
    end
  end

  test "reader and writer reject equivalent mutations" do
    m = example("b1c2-1.kvn")
    {:ok, bytes} = Cdm.encode(m)

    for {bad, old, new} <- [
          {put_in(m.relative["MISS_DISTANCE"], -1.0), "715.0 [m]", "-1.0 [m]"},
          {put_in(m.header.message_id, nil), "MESSAGE_ID = 201113719185\n", ""},
          {put_in(m.relative["MAHALANOBIS_DISTANCE"], 1.0), "OBJECT = OBJECT1",
           "MAHALANOBIS_DISTANCE = 1\nOBJECT = OBJECT1"},
          {first(m, &put_in(&1.metadata["MANEUVERABLE"], "MAYBE")), "MANEUVERABLE = YES",
           "MANEUVERABLE = MAYBE"},
          {first(m, &put_in(&1.metadata["REF_FRAME"], "GCRF")), "REF_FRAME = EME2000",
           "REF_FRAME = GCRF"},
          {first(m, &put_in(&1.additional["SEDR"], -1.0)), "X = 2570",
           "SEDR = -1 [W/kg]\nX = 2570"},
          {first(m, &put_in(&1.covariance.values, Tuple.delete_at(&1.covariance.values, 20))),
           "CNDOT_NDOT = 5.529e-5 [m**2/s**2]\n", ""}
        ] do
      assert bytes =~ old
      assert {:error, %ParseError{}} = Cdm.decode(String.replace(bytes, old, new, global: false))
      for f <- [:xml, :kvn], do: assert({:error, %ParseError{}} = Cdm.encode(bad, format: f))
    end

    draft = example("p11-3.kvn")

    for bad <- [
          first(draft, &put_in(&1.metadata["EPHEMERIS_NAME"], "ODM")),
          first(draft, &put_in(&1.covariance.kind, :sigma_eigenvectors)),
          first(draft, &put_in(&1.alt_covariance.kind, :unknown)),
          first(draft, &put_in(&1.alt_covariance.frame, "ITRF")),
          first(draft, &put_in(&1.metadata["ALT_COV_TYPE"], "CSIG3EIGVEC3")),
          first(draft, &update_in(&1.metadata, fn a -> Map.delete(a, "ALT_COV_REF_FRAME") end)),
          put_in(draft.relative["COLLISION_PROBABILITY"], {0.5}),
          put_in(draft.relative["COLLISION_PROBABILITY"], 0.5),
          %{draft | user_defined: [{"A", "1"}, {"A", "2"}]},
          %{m | user_defined: [{"A", "1"}]},
          first(m, &put_in(&1.comments[:unknown], ["comment"])),
          first(m, &put_in(&1.od["MASS"], 1.0))
        ],
        do: assert({:error, %ParseError{}} = Cdm.encode(bad))
  end

  test "trailing KVN comments cannot cross object or user boundaries" do
    m = example("p11-1.kvn")

    for index <- [0, 1], user <- [[], [{"SOURCE", "example"}]] do
      obj = elem(m.objects, index)
      obj = put_in(obj.comments[:covariance_metadata], ["This object's covariance"])
      doc = %{m | objects: put_elem(m.objects, index, obj), user_defined: user}
      roundtrip(doc, :xml, doc)
      assert {:error, %ParseError{reason: :unexpected_comment}} = Cdm.encode(doc)
    end
  end

  test "wire limits, strict output and comment-only blocks" do
    m = example("b1c2-1.kvn")
    assert {:error, %{reason: :unsupported_version}} = Cdm.encode(m, version: "2.0")

    assert {:error, %{reason: :invalid_line}} =
             Cdm.encode(put_in(m.header.comments, [String.duplicate("a", 247)]))

    assert {:error, %{reason: :invalid_character}} = Cdm.encode(put_in(m.header.comments, ["é"]))

    assert {:error, %{reason: :invalid_character}} =
             Cdm.encode(put_in(m.header.comments, ["a\0"]), format: :xml)

    escaped = put_in(m.header.comments, ["é & < > \""])
    assert roundtrip(escaped, :xml, escaped) =~ "é &amp; &lt; &gt; &quot;"
    partial = put_in(m.relative["RELATIVE_POSITION_R"], 1.0)
    roundtrip(partial, :kvn, partial)
    assert {:error, %{reason: :missing_keyword}} = Cdm.encode(partial, format: :xml)
    notes = first(m, &%{&1 | comments: %{data: ["one"], od: ["two"]}})
    roundtrip(notes, :xml, notes)
    roundtrip(notes, :kvn, first(m, &%{&1 | comments: %{state: ["one", "two"]}}))
    {:ok, bytes} = Cdm.encode(m)

    {:ok, signed} =
      Cdm.decode(String.replace(bytes, "X = 2570", "SEDR = -1 [W/kg]\nX = 2570"),
        profile: :producer
      )

    assert signed.deviations != []
    assert {:error, %{reason: :invalid_value, keyword: "SEDR"}} = Cdm.encode(signed)
  end
end
