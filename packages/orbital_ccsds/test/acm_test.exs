defmodule Orbital.Ccsds.AcmTest do
  use ExUnit.Case, async: true
  alias Orbital.Ccsds
  alias Orbital.Ccsds.{Acm, Ndm.Comprehensive.History, ParseError}
  import AcmExamples

  for name <- ~w(g6 g7 g8 g9 g12 exchange) do
    test "#{name} round trips and produces identical push, fold and stream events" do
      m = message(unquote(name))

      for format <- [:kvn, :xml] do
        assert {:ok, data} = Acm.encode_to_iodata(m, format: format)
        bytes = IO.iodata_to_binary(data)
        assert {:ok, ^m} = Ccsds.decode(bytes)
        assert {:ok, ^m} = Acm.decode(bytes)
        chunks = for <<c <- bytes>>, do: <<c>>
        events = Enum.to_list(Acm.stream(chunks, batch_size: 2))
        assert {:ok, rev} = Acm.reduce([bytes], [], &[&1 | &2], batch_size: 2)
        assert Enum.reverse(rev) == events

        {decoder, acc} =
          Enum.reduce(chunks, {Acm.Decoder.new(batch_size: 2), []}, fn c, {d, a} ->
            {:ok, d, a} = Acm.Decoder.feed(d, c, a, &[&1 | &2])
            {d, a}
          end)

        assert {:ok, ^rev} = Acm.Decoder.finish(decoder, acc, &[&1 | &2])

        for size <- [1, 2, 3] do
          assert {:ok, other} = Acm.decode(bytes, batch_size: size)
          assert Acm.encode(other, format: format) == {:ok, bytes}
        end
      end
    end
  end

  test "mixed collection with reversed order and leading comments" do
    [apm, aem, acm] =
      Regex.scan(~r/<(?:apm|aem|acm) .*?<\/(?:apm|aem|acm)>/s, collection()) |> List.flatten()

    assert {:ok, %Orbital.Ccsds.Ndm{messages: [%Acm{}, %Ccsds.Aem{}, %Ccsds.Apm{}]}} =
             Ccsds.decode_ndm("<ndm><COMMENT>test</COMMENT>" <> acm <> aem <> apm <> "</ndm>")
  end

  test "indexed relative and absolute batches retain civil labels, leap and precision errors" do
    assert {:ok, m} = Acm.decode_file("test/fixtures/acm/g6.kvn", batch_size: 2)
    h = hd(m.attitudes).rows
    assert Enum.count(h) == 3
    assert History.fetch(h, 2) == {:ok, Enum.at(h, -1)}
    assert History.time(h, 2) == {:ok, 0.5}
    assert :error == History.fetch(h, -1)
    assert :error == History.time(h, 3)
    labels = ~w(2016-366T23:59:59.123 2016-366T23:59:60 2017-001T00:00:00.1234567890123456)
    [b] = m.attitudes
    rows = Enum.zip_with(labels, Enum.to_list(h), &put_elem(&2, 0, &1))

    for fmt <- [:kvn, :xml] do
      {:ok, bytes} = Acm.encode(%{m | attitudes: [%{b | rows: rows}]}, format: fmt)
      {:ok, a} = Acm.decode(bytes, batch_size: 2)
      x = hd(a.attitudes).rows
      assert Enum.slice(x, 1, 2) == tl(rows)
      assert {:ok, _, 123_000_000_000_000} = History.time(x, 0)
      assert {:error, :unrepresentable_utc_leap_second} = History.time(x, 1)
      assert {:error, :excess_epoch_precision} = History.time(x, 2)
      assert {:ok, %{scale: :tai}} = Acm.epoch(a, Enum.at(labels, 1))
      assert {:ok, ^bytes} = Acm.encode(a, format: fmt)
    end

    assert {:error, :enoent} = Acm.decode_file("test/fixtures/acm/missing")
  end

  test "all schema element sets, ordered sensors and repeated blocks" do
    for fmt <- [:xml, :kvn] do
      {:ok, bytes} = Acm.encode(maximal(), format: fmt)
      assert {:ok, m} = Acm.decode(bytes)
      assert length(m.attitudes) == 10
      for i <- 6..9, do: assert({:error, :unsupported_attitude_type} == Acm.attitudes(m, i))
      assert {:error, :unknown_history} = Acm.attitudes(m, -1)
      assert {:error, :unknown_history} = Acm.covariances(m, 6)

      for i <- 0..5 do
        {:ok, %{units: u, samples: [{_, diag}]}} = Acm.covariances(m, i)
        assert length(u) == tuple_size(diag)
      end

      assert {:ok, ^bytes} = Acm.encode(m, format: fmt)
    end

    assert Enum.map(message("g7").determination.children, & &1["SENSOR_NUMBER"]) == [1, 2, 5, 6]
  end

  test "wire-only derivatives and invalid rotations fail explicitly at conversion" do
    m = message("exchange")
    b = Enum.at(m.attitudes, 4)

    for {type, count} <- [{"Q_DOT", 4}, {"EULER_RATE", 3}] do
      f = Map.merge(b.fields, %{"RATE_TYPE" => type, "NUMBER_STATES" => 9 + count})
      row = List.to_tuple(Tuple.to_list(Enum.at(b.rows, 0)) ++ List.duplicate(0.0, count))
      {:ok, data} = Acm.encode(%{m | attitudes: [%{b | fields: f, rows: [row]}]})
      {:ok, a} = Acm.decode(data)
      assert {:error, :unsupported_derivative_pairing} = Acm.attitudes(a, 0)
    end

    for value <- [-1.0, 0.7, 1.0e300] do
      bad = put_elem(Enum.at(b.rows, 0), 9, value)

      assert {:error, %{reason: :invalid_dcm}} =
               Acm.attitudes(%{m | attitudes: [%{b | rows: [bad]}]}, 0)
    end

    {:ok, m} = Acm.decode(String.replace(bytes("g6"), "0.73566", "0.0"))
    assert {:error, %{reason: :invalid_norm}} = Acm.attitudes(m, 0)
  end

  test "XML omits explicit NONE and rejects unrepresentable metadata, bases and multiple targets" do
    m = message("exchange")
    a = Enum.at(m.attitudes, 4)
    a = %{a | fields: Map.put(a.fields, "RATE_TYPE", "NONE")}
    ad = m.determination
    ad = %{ad | fields: Map.merge(ad.fields, %{"COV_TYPE" => "NONE", "RATE_STATES" => "NONE"})}
    m = %{m | attitudes: [a], covariances: [], determination: ad}
    {:ok, k} = Acm.encode(m)
    assert {:ok, ^m} = Acm.decode(k)
    {:ok, x} = Acm.encode(m, format: :xml)
    refute x =~ "NONE"

    for {key, msg} <- [
          {"CLASSIFICATION", %{m | metadata: Map.put(m.metadata, "CLASSIFICATION", "PUBLIC")}},
          {"MAN_PURPOSE",
           %{
             m
             | maneuvers: [
                 %{
                   hd(m.maneuvers)
                   | fields:
                       Map.merge(hd(m.maneuvers).fields, %{
                         "MAN_PURPOSE" => "MOM_DESAT, ATT_ADJUST",
                         "TARGET_ATTITUDE" => {0, 0, 0, 1}
                       })
                 }
               ]
           }}
        ] do
      assert {:ok, data} = Acm.encode(msg)
      assert {:ok, _} = Acm.decode(data)

      assert {:error, %{reason: :unrepresentable_xml, keyword: ^key}} =
               Acm.encode(msg, format: :xml)
    end

    {:ok, m} = Acm.decode(String.replace(bytes("g9"), "DETERMINED_OBC", "LOCAL"))
    assert {:error, %{keyword: "COV_BASIS"}} = Acm.encode(m, format: :xml)
  end

  test "malformed fields and conditional requirements locate the failing line in both encodings" do
    for fmt <- [:kvn, :xml] do
      {:ok, src} = Acm.encode(message("exchange"), format: fmt)

      for {field, replacement, reason, key, at} <- [
            {"OBJECT_NAME", nil, :missing_keyword, "OBJECT_NAME", "META_STOP"},
            {"EPOCH_TZERO", nil, :missing_keyword, "EPOCH_TZERO", "META_STOP"},
            {"TIME_SYSTEM", nil, :missing_keyword, "TIME_SYSTEM", "META_STOP"},
            {"NUMBER_STATES", "6", :invalid_value, "NUMBER_STATES", "0.0 0.0 0.0 0.6"},
            {"ATT_TYPE", "INVALID", :invalid_value, "ATT_TYPE", nil},
            {"RATE_TYPE", "INVALID", :invalid_value, "RATE_TYPE", nil},
            {"REF_FRAME_A", nil, :missing_keyword, "REF_FRAME_A", "0.0 0.0 0.0 0.6"},
            {"EULER_ROT_SEQ", nil, :missing_keyword, "EULER_ROT_SEQ", "0.0 30.0"},
            {"EULER_ROT_SEQ", "XXY", :invalid_value, "EULER_ROT_SEQ", nil},
            {"CP_REF_FRAME", nil, :missing_keyword, "CP_REF_FRAME", "PHYS_STOP"},
            {"CP", "1.0 2.0", :invalid_value, "CP", nil},
            {"WET_MASS", "-1.0", :invalid_value, "WET_MASS", nil},
            {"COV_TYPE", "UNKNOWN", :invalid_value, "COV_TYPE", nil},
            {"MAN_PURPOSE", nil, :missing_keyword, "MAN_PURPOSE", "MAN_STOP"},
            {"MAN_BEGIN_TIME", nil, :missing_keyword, "MAN_BEGIN_TIME", "MAN_STOP"},
            {"MAN_DURATION", nil, :missing_keyword, "MAN_END_TIME", "MAN_STOP"},
            {"MAN_DURATION", "-2.0", :invalid_value, "MAN_DURATION", nil},
            {"MAN_END_TIME", "0.0", :invalid_interval, "MAN_END_TIME", "MAN_STOP"},
            {"TARGET_MOMENTUM", nil, :missing_keyword, "TARGET_MOMENTUM", "MAN_STOP"},
            {"TARGET_MOM_FRAME", nil, :missing_keyword, "TARGET_MOM_FRAME", "MAN_STOP"},
            {"TARGET_ATTITUDE", nil, :missing_keyword, "TARGET_ATTITUDE", "MAN_STOP"},
            {"TARGET_SPINRATE", nil, :missing_keyword, "TARGET_SPINRATE", "MAN_STOP"},
            {"AD_METHOD", "BAD", :invalid_value, "AD_METHOD", nil},
            {"ATTITUDE_STATES", nil, :missing_keyword, "ATTITUDE_STATES", "AD_STOP"},
            {"SENSOR_NUMBER", nil, :missing_keyword, "SENSOR_NUMBER", "SENSOR_STOP"},
            {"SENSOR_NUMBER", "3", :invalid_value, "SENSOR_NUMBER", "SENSOR_STOP"},
            {"SENSOR_FREQUENCY", "0", :invalid_value, "SENSOR_FREQUENCY", nil},
            {"NUMBER_SENSOR_NOISE_COVARIANCE", "3", :invalid_value, "SENSOR_NOISE_STDDEV",
             "SENSOR_STOP"}
          ] do
        lines = String.split(src, "\n")

        i =
          Enum.find_index(
            lines,
            &(String.starts_with?(
                &1,
                if(fmt == :xml, do: "<" <> field <> ">", else: field <> " = ")
              ) or String.starts_with?(&1, "<" <> field <> " units="))
          )

        line = Enum.at(lines, i)

        changed =
          cond do
            is_nil(replacement) -> ""
            fmt == :xml -> Regex.replace(~r/>[^<]*</, line, ">#{replacement}<")
            true -> field <> " = " <> replacement
          end

        bad = List.replace_at(lines, i, changed)

        marker =
          case at do
            nil ->
              nil

            "META_STOP" when fmt == :xml ->
              "</metadata>"

            "SENSOR_STOP" when fmt == :xml ->
              "</sensorData>"

            _ ->
              if fmt == :xml and String.ends_with?(at, "_STOP"),
                do: "</" <> String.downcase(String.trim_trailing(at, "_STOP")) <> ">",
                else: at
          end

        start = if field == "SENSOR_NUMBER" and replacement == "3", do: i + 6, else: i

        n =
          if marker,
            do: start + 1 + Enum.find_index(Enum.drop(bad, start), &String.contains?(&1, marker)),
            else: i + 1

        assert {:error, %ParseError{reason: ^reason, keyword: ^key, line: ^n}} =
                 Acm.decode(Enum.join(bad, "\n"))
      end
    end
  end

  test "history errors point at the offending row, including across flushes" do
    for fmt <- [:kvn, :xml],
        {name, tag, first, second} <- [
          {"g6", "attLine", "0.0 0.73566", "0.25 0.73529"},
          {"g9", "covLine", "0.0 6.74", "1.096694 6.74"}
        ] do
      {:ok, data} = Acm.encode(message(name), format: fmt)
      [a, _] = String.split(data, first, parts: 2)
      n = length(String.split(a, "\n"))

      for {replacement, reason} <- [
            {"0.0 1.0", :non_increasing_time},
            {"2000-001T12:00:00 1.0", :mixed_time_tags},
            {"1.0", :invalid_row_width}
          ] do
        bad = String.replace(data, second, replacement, global: false)
        assert bad != data
        line = n + 1

        assert {:error, %{keyword: ^tag, reason: ^reason, line: ^line, segment: 0}} =
                 Acm.decode(bad, batch_size: 1)
      end
    end
  end

  test "version, sequence, bounds and exclusive maneuver timing are checked on both paths" do
    m = message("exchange")
    [a | _] = m.maneuvers

    for fmt <- [:kvn, :xml] do
      {:ok, b} = Acm.encode(m, format: fmt)
      bad = String.replace(b, "2.0", "3.0", global: false)
      n = if fmt == :kvn, do: 1, else: 2

      assert {:error, %{line: ^n, reason: :unsupported_version, keyword: "CCSDS_ACM_VERS"}} =
               Acm.decode(bad)

      for {msg, reason, k} <- [
            {%{m | metadata: Map.put(m.metadata, "ACM_DATA_ELEMENTS", "COV")}, :invalid_value,
             "ACM_DATA_ELEMENTS"},
            {%{m | metadata: Map.merge(m.metadata, %{"START_TIME" => 2.0, "STOP_TIME" => 1.0})},
             :invalid_interval, "STOP_TIME"},
            {%{m | maneuvers: [%{a | fields: Map.put(a.fields, "MAN_END_TIME", 40.0)}]},
             :unexpected_keyword, "MAN_DURATION"},
            {%{
               m
               | determination: %{
                   m.determination
                   | fields: Map.put(m.determination.fields, "NUMBER_STATES", 5)
                 }
             }, :invalid_value, "NUMBER_STATES"}
          ] do
        assert {:error, %{reason: ^reason, keyword: ^k}} = Acm.encode(msg, format: fmt)
      end

      unit = if fmt == :kvn, do: "[kg]", else: "units=\"kg\""
      bad = String.replace(b, unit, if(fmt == :kvn, do: "[m]", else: "units=\"m\""))
      line = length(String.split(hd(String.split(b, unit)), "\n"))

      assert {:error, %{reason: :invalid_unit, keyword: "WET_MASS", line: ^line}} =
               Acm.decode(bad)
    end
  end

  test "ACM block multiplicities, nesting and keyword order are strict in both encodings" do
    for fmt <- [:kvn, :xml] do
      {:ok, data} = Acm.encode(message("exchange"), format: fmt)
      lines = String.split(data, "\n")
      field = fn k, v -> if fmt == :kvn, do: "#{k} = #{v}", else: "<#{k}>#{v}</#{k}>" end
      start = fn k -> if fmt == :kvn, do: String.upcase(k) <> "_START", else: "<#{k}>" end
      stop = fn k -> if fmt == :kvn, do: String.upcase(k) <> "_STOP", else: "</#{k}>" end
      comment = if fmt == :kvn, do: "COMMENT late", else: "<COMMENT>late</COMMENT>"
      sensor = if fmt == :kvn, do: "SENSOR_START", else: "<sensorData/>"

      insert = fn before, extra, offset, reason, keyword ->
        i = if is_integer(before), do: before, else: Enum.find_index(lines, &(&1 == before))
        bad = List.insert_at(lines, i, extra) |> Enum.join("\n")
        line = i + offset + 1

        assert {:error, %ParseError{reason: ^reason, keyword: ^keyword, line: ^line}} =
                 Acm.decode(bad)
      end

      for {prior, illegal} <- [
            {"phys", "phys"},
            {"ad", "ad"},
            {"user", "user"},
            {"cov", "phys"},
            {"man", "att"}
          ] do
        i = Enum.find_index(lines, &(&1 == stop.(prior)))

        insert.(
          i + 1,
          if(fmt == :xml, do: "<#{illegal}/>", else: start.(illegal)),
          0,
          :unexpected_block,
          illegal
        )
      end

      insert.(
        start.("phys"),
        sensor,
        0,
        :unexpected_block,
        if(fmt == :xml, do: "sensorData", else: "sensor")
      )

      insert.(field.("SENSOR_NUMBER", 1), comment, 0, :unexpected_comment, "COMMENT")
      insert.(field.("REF_FRAME_B", "SC_BODY_1"), comment, 0, :unexpected_comment, "COMMENT")

      insert.(
        field.("NUMBER_STATES", 7),
        field.("ATT_TYPE", "QUATERNION"),
        1,
        :unexpected_keyword,
        "NUMBER_STATES"
      )

      insert.(
        field.("RATE_TYPE", "ANGVEL"),
        field.("EULER_ROT_SEQ", "XYZ"),
        2,
        :unexpected_keyword,
        "EULER_ROT_SEQ"
      )

      insert.(stop.("ad"), field.("SIGMA_U", "0.1"), 0, :unexpected_keyword, "SIGMA_U")
      insert.(stop.("phys"), field.("NOT_A_FIELD", 1), 0, :unknown_keyword, "NOT_A_FIELD")

      i = Enum.find_index(lines, &(&1 == start.("ad")))
      {head, ad} = Enum.split(lines, i)

      bad =
        head ++
          Enum.map(ad, fn line ->
            if line == field.("NUMBER_STATES", 6), do: field.("NUMBER_STATES", 5), else: line
          end)

      n = Enum.find_index(lines, &(&1 == stop.("ad"))) + 1

      assert {:error, %ParseError{reason: :invalid_value, keyword: "NUMBER_STATES", line: ^n}} =
               Acm.decode(Enum.join(bad, "\n"))
    end
  end
end
