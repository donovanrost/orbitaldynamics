defmodule Orbital.Ccsds.XmlTest do
  use ExUnit.Case, async: true
  alias Orbital.Ccsds.{Oem, Opm, ParseError}
  alias Orbital.Ccsds.Syntax.Xml

  defp events(bytes) do
    Xml.reduce(bytes, [], fn event, line, acc -> [{line, event} | acc] end) |> Enum.reverse()
  end

  defp invalid(bytes) do
    error = assert_raise ParseError, fn -> events(bytes) end
    assert error.reason == :invalid_xml
    assert is_integer(error.line)
    error
  end

  test "refuses all DTDs and never resolves general or parameter entities" do
    for subset <- [
          "<!ENTITY a 'ab'><!ENTITY b '&a;&a;&a;&a;'><!ENTITY c '&b;&b;&b;&b;'>",
          "<!ENTITY c SYSTEM 'file:///etc/passwd'>",
          "<!ENTITY % p SYSTEM 'https://invalid.example/dtd'>%p;"
        ] do
      assert invalid("<!-- prolog -->\n<!DOCTYPE x [#{subset}]><x>&c;</x>").line == 2
    end

    for ref <- [
          "&other;",
          "&lt",
          "&#0;",
          "&#xD800;",
          "&#xFFFE;",
          "&#x110000;",
          "&#-1;",
          "&#x;",
          "&#X41;"
        ] do
      invalid("<x>#{ref}</x>")
      invalid("<x a='#{ref}'/>")
    end
  end

  test "normalizes literals before references and combines CDATA and split text" do
    bytes =
      "\uFEFF<?xml version='1.0' encoding='uTf-8' standalone='no'?>\r\n" <>
        "<?tool abc?><x a='\t\r\n&#10;&#xD; '>" <>
        "&lt;&amp;<!-- comment --><?pi?><![CDATA[<raw>&\r]]>&gt;&quot;&apos;&#x1F680;</x><!--end-->"

    assert [{2, {:leaf, "", "x", [{{"", "a"}, "  \n\r "}], "<&<raw>&\n>\"'🚀", 4}}] = events(bytes)

    assert [
             {1, {:start, "", "x", []}},
             {1, {:leaf, "", "y", [], "", 1}},
             {2, {:leaf, "", "z", [], "", 2}},
             {2, :end}
           ] =
             events("<x><y/>\n<!--ok--><?test?><z/></x>")
  end

  test "declarations, whitespace, characters and document structure" do
    for xml <- [
          "",
          "<a/>x",
          "<a/><b/>",
          "<a/>\u00A0",
          "<x></y>",
          "<x a='<'/>",
          "<x a='1'b='2'/>",
          "<x>]]></x>",
          "<x><!-- a--b --></x>",
          "<x><!--a---></x>",
          "<x><?XML?></x>",
          "<x><?xml version='1.0'?></x>",
          " <?xml version='1.0'?><x/>",
          "<?xml version='1.1'?><x/>",
          "<?xml version='1.0' standalone='maybe'?><x/>",
          "<?xml encoding='UTF-8'?><x/>",
          "<1bad/>",
          "<a:b:c/>",
          "<a:/>",
          "<:a/>",
          "<x><!DOCTYPE x></x>",
          "<![CDATA[x]]><x/>"
        ] do
      invalid(xml)
    end

    assert invalid("<?xml version='1.0' encoding='UTF-16'?><x/>").keyword == "encoding"

    for c <- [<<0>>, <<11>>, <<31>>, <<255>>, <<0xC0, 0xAF>>, "\uFFFE", "\uFFFF"] do
      for xml <- [
            "<x>#{c}</x>",
            "<x a=\"#{c}\"/>",
            "<x><!--#{c}--></x>",
            "<x><![CDATA[#{c}]]></x>"
          ],
          do: invalid(xml)
    end
  end

  test "namespace scopes, reserved bindings, raw and expanded duplicates" do
    assert [
             {1, {:start, "u", "r", []}},
             {1, {:leaf, "v", "π", [{{"", "a"}, "x"}], "", 1}},
             {1, {:leaf, "", "x", [], "", 1}},
             {1, {:leaf, "u", "z", [], "", 1}},
             {1, :end}
           ] =
             events("<r xmlns='u'><p:π a='x' xmlns:p='v'/><x xmlns=''/><z/></r>")

    for attrs <- [
          "a='1' a='2'",
          "xmlns='a' xmlns='b'",
          "xmlns:p='u' xmlns:p='v'",
          "xmlns:p='u' xmlns:q='u' p:a='1' q:a='2'",
          "p:a='1'",
          "xmlns:p=''",
          "xmlns:xml='wrong'",
          "xmlns:xmlns='bad'",
          "xmlns='http://www.w3.org/XML/1998/namespace'",
          "xmlns:p='http://www.w3.org/2000/xmlns/'"
        ] do
      invalid("<x #{attrs}/>")
    end

    invalid("<p:x/>")
    invalid("<x xmlns:p='u'><y xmlns:p=''/></x>")
    invalid("<x><p:y xmlns:p='u'/><p:y/></x>")
    xml = File.read!(Path.join(__DIR__, "fixtures/g05.xml"))
    assert {:ok, msg} = Opm.decode(xml)
    assert {:ok, ^msg} = Opm.decode("\uFEFF" <> xml)
    assert {:error, %ParseError{reason: :invalid_xml}} = Opm.decode("\uFEFF\uFEFF" <> xml)

    prefixed =
      xml
      |> String.replace("<opm ", "<p:opm xmlns:p='urn:ccsds:schema:ndmxml' ")
      |> String.replace("</opm>", "</p:opm>")

    assert {:ok, ^msg} = Opm.decode(prefixed)

    assert {:ok, ^msg} =
             Opm.decode(String.replace(xml, "<opm ", "<opm xmlns='urn:ccsds:schema:ndmxml' "))
  end

  test "bounded depth, attribute count and byte sizes" do
    assert length(events(:binary.copy("<x>", 64) <> :binary.copy("</x>", 64))) == 127
    assert invalid(:binary.copy("<x>", 100_000)).keyword == "depth"
    attrs = fn n -> Enum.map_join(1..n, fn i -> " a#{i}='x'" end) end
    assert [_] = events("<x" <> attrs.(256) <> "/>")
    assert invalid("<x" <> attrs.(10_000) <> "/>").keyword == "attributes"
    limit = 1_048_576
    tag = fn n -> "<x a=\"" <> :binary.copy("a", n - 9) <> "\"/>" end
    assert [_] = events(tag.(limit))
    assert invalid(tag.(limit + 1)).keyword == "start tag"
    assert invalid(tag.(limit + 10)).keyword == "attribute value"
    text = :binary.copy("a", limit)
    assert [_] = events("<x>" <> text <> "</x>")
    assert invalid("<x>" <> text <> "a</x>").keyword == "text"
    assert invalid("<x>" <> text <> "<![CDATA[a]]></x>").keyword == "text"
  end

  test "ODM XML accepts finite schema doubles across state, covariance and maneuver fields" do
    for {module, file, key} <- [
          {Opm, "g02", "X"},
          {Opm, "g02", "MAN_DV_1"},
          {Opm, "g03", "CX_X"},
          {Oem, "g13", "X"},
          {Oem, "g13", "CX_X"}
        ] do
      {:ok, message} = module.decode(File.read!(Path.join(__DIR__, "fixtures/#{file}.kvn")))
      {:ok, xml} = module.encode(message, format: :xml)
      field = ~r/(<#{key}[^>]*>)[^<]+/
      assert Regex.match?(field, xml)

      decode = fn value ->
        module.decode(Regex.replace(field, xml, fn _, open -> open <> value end, global: false))
      end

      for {form, canonical} <- [
            {"1E3", "1000.0"},
            {".5", "0.5"},
            {"5.", "5.0"},
            {"12.5e3", "12500.0"}
          ] do
        assert {:ok, expected} = decode.(canonical)
        assert {:ok, ^expected} = decode.(form)
      end

      for invalid <- ["INF", "-INF", "NaN", "1e400"] do
        assert {:error, %ParseError{reason: :invalid_number, keyword: ^key}} = decode.(invalid)
      end
    end
  end

  @first """
  <stateVector>
  <EPOCH>2019-12-18T12:00:00.331</EPOCH>
  <X units="km">2789.619</X>
  <Y units="km">-280.045</Y>
  <Z units="km">-1746.755</Z>
  <X_DOT units="km/s">4.73372</X_DOT>
  <Y_DOT units="km/s">-2.49586</Y_DOT>
  <Z_DOT units="km/s">-1.04195</Z_DOT>
  </stateVector>
  """
  defp model do
    {:ok, m} = Oem.decode(File.read!(Path.join(__DIR__, "fixtures/g11.kvn")))
    m
  end

  test "row serialization, finite integer check and order across batch boundaries" do
    m = model()
    [s | rest] = m.segments

    for count <- [1024, 2049] do
      rows = Stream.cycle(s.states) |> Enum.take(count)

      message = %{
        m
        | segments: [Oem.Segment.new!(s.metadata, rows, s.covariances, s.comments) | rest]
      }

      assert {:ok, xml} = Oem.encode(message, format: :xml)
      assert String.contains?(xml, @first)
      assert {:ok, ^message} = Oem.decode(xml)
      assert {:ok, kvn} = Oem.encode(message)
      mixed = String.replace(kvn, " 2789.619 ", "\t2789.619  ")
      assert mixed != kvn
      assert {:ok, ^message} = Oem.decode(mixed)
    end

    bad = put_elem(Enum.at(s.states, 0), 1, Integer.pow(10, 400))

    error = assert_raise ParseError, fn -> Oem.Segment.new!(s.metadata, [bad]) end
    assert error.reason == :invalid_number
  end

  test "field errors point to opening lines, row errors to closing lines, truncation to EOF" do
    {:ok, xml} = Oem.encode(model(), format: :xml)

    for {from, to, reason, line} <- [
          {"<X units=\"km\">2789.619</X>", "<BAD/>", :unknown_keyword, 27},
          {"2789.619", "\r\nbad\r", :invalid_number, 27},
          {"<X units=\"km\">2789.619</X>", "", :missing_keyword, 33},
          {"<EPOCH>2019", "<EPOCH>1999", :epoch_out_of_span, 33},
          {"</X>", "</X><X>0</X>", :duplicate_keyword, 27},
          {"</X>", "</X><X_DDOT>0</X_DDOT>", :missing_keyword, 33}
        ] do
      assert {:error, %ParseError{reason: ^reason, line: ^line}} =
               Oem.decode(String.replace(xml, from, to, global: false))
    end

    assert invalid("<x>\r\n<y>\r").line == 3
    assert invalid("<x>\n<!--\n").line == 3
    assert invalid("<x>\n</bad>").line == 2
  end
end
