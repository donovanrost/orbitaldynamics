Code.require_file("../dev/cdm_examples.exs", __DIR__)

defmodule Orbital.Ccsds.NdmWriterTest do
  use ExUnit.Case, async: true
  alias Orbital.Ccsds
  alias Orbital.Ccsds.{Ndm, ParseError, Number}

  defp read(name), do: File.read!(Path.join([__DIR__, "fixtures", name]))

  defp message(bytes) do
    {:ok, m} = Ccsds.decode(bytes)
    m
  end

  defp collection(bytes) do
    {:ok, m} = Ccsds.decode_ndm(bytes)
    m
  end

  defp roundtrip(doc, opts \\ []) do
    assert {:ok, io} = Ccsds.encode_ndm_to_iodata(doc, opts)
    assert is_list(io)
    xml = IO.iodata_to_binary(io)
    assert {:ok, ^xml} = Ccsds.encode_ndm(doc, opts)
    assert length(:binary.matches(xml, "<?xml")) == 1
    assert length(:binary.matches(xml, "xmlns:")) == 1

    assert length(Regex.scan(~r/<[a-z]+ id="CCSDS_[A-Z]+_VERS" version="[123]\.0">/, xml)) ==
             length(doc.messages)

    assert collection(xml) == doc
    xml
  end

  test "annex combinations retain root notes, independent headers and order" do
    g21 = collection(read("g21.xml"))
    g12 = collection(read("adm/g12.xml"))
    assert length(g12.comments) == 1
    g22 = collection(OcmExamples.collection())
    assert length(g22.comments) == 3
    # Three published OPM components exceed the shared 16-digit wire precision.
    [opm | rest] = g22.messages
    [segment] = opm.segments

    state =
      Map.new(segment.blocks.state, fn
        {"EPOCH", _} = epoch -> epoch
        {k, x} -> {k, Number.read(Number.format(x), nil, k)}
      end)

    expected = %{
      g22
      | messages: [%{opm | segments: [put_in(segment.blocks.state, state)]} | rest]
    }

    for edition <- ["3.0.0", "4.0.0"] do
      assert {:ok, xml} = Ccsds.encode_ndm(g22, schema: edition)
      assert collection(xml) == expected
      assert roundtrip(g21, schema: edition) =~ "ndmxml-#{edition}-master-"
    end

    roundtrip(g12, schema: "4.0.0")

    assert {:error, %ParseError{member: 1, reason: :incompatible_versions}} =
             Ccsds.encode_ndm(g12, schema: "3.0.0")
  end

  test "root metadata and mirror are escaped, independent of each member" do
    m = message(read("g07.kvn"))
    doc = %Ndm{messages: [m, m], message_id: "A & B", comments: ["a < b", "c > d"]}
    xml = roundtrip(doc, schema: {"4.0.0", "local.xsd?a=1&b=2"})
    assert xml =~ ~s(xsi:noNamespaceSchemaLocation="local.xsd?a=1&amp;b=2")
    assert xml =~ "<MESSAGE_ID>A &amp; B</MESSAGE_ID>"
    [before, last] = String.split(xml, "</omm>", parts: 2)
    broken = before <> "</omm>" <> String.replace(last, "CCSDS_OMM_VERS", "bad")
    assert {:error, %ParseError{member: 2}} = Ccsds.decode_ndm(broken)

    for text <- ["<MESSAGE_ID>duplicate</MESSAGE_ID>", "<COMMENT>early</COMMENT>"] do
      assert {:error, %ParseError{keyword: "MESSAGE_ID"}} =
               Ccsds.decode_ndm(String.replace(xml, "<MESSAGE_ID>A", text <> "<MESSAGE_ID>A"))
    end

    for tag <- ["COMMENT", "MESSAGE_ID"] do
      assert {:error, %ParseError{keyword: ^tag}} =
               Ccsds.decode_ndm(String.replace(xml, "</ndm>", "<#{tag}/></ndm>"))
    end
  end

  test "published, draft and legacy combinations" do
    cdm = message(CdmExamples.repaired("b1c2-1.kvn"))
    draft = message(CdmExamples.repaired("p11-3.kvn"))
    acm = List.last(collection(read("adm/g12.xml")).messages)
    [_, _, oem, ocm] = collection(OcmExamples.collection()).messages
    tdm = message(read("tdm/e01.kvn"))
    old_tdm = put_in(tdm.header.version, "1.0")
    old_oem = %{oem | header: %{oem.header | version: "2.0", message_id: nil}}
    apm = message(read("adm/v1-apm1.kvn"))
    roundtrip(%Ndm{messages: [cdm, oem, tdm, acm]})
    roundtrip(%Ndm{messages: [draft, acm, tdm]})
    roundtrip(%Ndm{messages: [old_tdm, old_tdm]})

    for {a, b, tag} <- [
          {cdm, draft, "cdm"},
          {draft, cdm, "cdm"},
          {apm, acm, "acm"},
          {old_oem, ocm, "ocm"},
          {old_tdm, cdm, "cdm"},
          {draft, apm, "apm"}
        ] do
      assert {:error, %ParseError{member: 2, keyword: ^tag, reason: :incompatible_versions}} =
               Ccsds.encode_ndm(%Ndm{messages: [a, b]})
    end

    for m <- [draft, old_tdm] do
      assert {:error, %ParseError{member: 1, reason: :incompatible_versions}} =
               Ccsds.encode_ndm(%Ndm{messages: [m]}, schema: "4.0.0")
    end
  end

  test "pretty-printed identifiers trim padding while XML comments retain whitespace" do
    note = "\n  one\n\ttwo\n"

    cdm =
      read("cdm/b1c2-4.xml")
      |> String.replace(~r/^<\?xml.*?\?>/, "")
      |> String.replace("<header>", "<header><COMMENT>#{note}</COMMENT>")

    doc =
      collection("<ndm><MESSAGE_ID>\n  ABC\n</MESSAGE_ID><COMMENT>#{note}</COMMENT>#{cdm}</ndm>")

    assert %Ndm{message_id: "ABC", comments: [^note], messages: [m]} = doc
    assert hd(m.header.comments) == note
    roundtrip(doc)
    assert {:ok, xml} = Ccsds.Cdm.encode(m, format: :xml)
    assert {:ok, ^m} = Ccsds.Cdm.decode(xml)
    assert {:error, %ParseError{reason: :invalid_character}} = Ccsds.Cdm.encode(m)

    assert {:error, %ParseError{reason: :invalid_character}} =
             Ccsds.encode_ndm(%{doc | comments: ["a\rb"]})
  end

  test "invalid documents and failing members are located" do
    m = message(CdmExamples.repaired("b1c2-1.kvn"))
    doc = %Ndm{messages: [m]}
    assert {:error, _} = Ccsds.encode_ndm(%Ndm{})
    assert {:error, _} = Ccsds.decode_ndm("<ndm/>")

    for opts <- [[format: :kvn], [schema: "5.0.0"], [namespace: "unknown"]] do
      assert {:error, %ParseError{reason: :invalid_option}} = Ccsds.encode_ndm(doc, opts)
    end

    for bad <- [%Ndm{}, put_in(m.header.message_id, nil)] do
      assert {:error, %ParseError{member: 2}} = Ccsds.encode_ndm(%Ndm{messages: [m, bad]})
    end
  end
end
