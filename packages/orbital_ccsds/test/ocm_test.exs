defmodule Orbital.Ccsds.OcmTest do
  use ExUnit.Case, async: true
  alias Orbital.Ccsds
  alias Orbital.Ccsds.{Ocm, ParseError, Covariance}
  alias Orbital.Foundation.{Epoch, Frame}
  alias Orbital.Foundation.Maneuver.{FiniteBurn, ImpulsiveBurn}
  import OcmExamples

  @head """
  CCSDS_OCM_VERS = 3.0
  CREATION_DATE = 2016-12-31T12:00:00
  ORIGINATOR = TEST
  META_START
  EPOCH_TZERO = 2016-12-31T23:59:59
  META_STOP
  """
  @row "0 1 2 3 4 5 6"
  defp msg(i) do
    {:ok, m} = Ocm.decode(repaired(i))
    m
  end

  defp traj(rows, fields \\ ""), do: @head <> "TRAJ_START\n" <> fields <> rows <> "\nTRAJ_STOP"

  defp man(c, row, extra \\ ""),
    do:
      @head <>
        "MAN_START\nMAN_ID = A\nMAN_DEVICE_ID = E\nMAN_COMPOSITION = " <>
        c <> "\n" <> extra <> row <> "\nMAN_STOP"

  defp roundtrip(m) do
    for format <- [:xml, :kvn] do
      assert {:ok, bytes} = Ocm.encode(m, format: format)
      assert {:ok, ^m} = Ocm.decode(bytes)
      assert {:ok, ^m} = Ccsds.decode(bytes)
      assert {:ok, io} = Ocm.encode_to_iodata(m, format: format)
      assert IO.iodata_to_binary(io) == bytes
    end
  end

  test "printed errata give stable locations before repairs" do
    for {i, n, k, r, index} <- [
          {15, 11, "trajLine", :invalid_row_width, 0},
          {16, 21, "UT1MUTC_AT_TZERO", :invalid_number, nil},
          {17, 60, "MAN_COMPOSITION", :invalid_composition, 1},
          {18, 32, "trajLine", :invalid_number, 1},
          {22, 63, "MAN_COMPOSITION", :invalid_composition, 0}
        ] do
      assert {:error, %ParseError{line: ^n, keyword: ^k, reason: ^r, segment: ^index}} =
               Ocm.decode(original(i))
    end

    assert {:error, %ParseError{keyword: "MASS", line: 45}} = Ccsds.decode_ndm(source(22))
  end

  test "Annex G trajectory, physical, deployment, OD, covariance and user sections" do
    for {i, counts, widths} <- [
          {15, [4], [10]},
          {16, [1], [7]},
          {17, [4, 10, 1], [10, 9, 9]},
          {18, [4, 4, 2], [10, 7, 9]},
          {19, [4, 2, 1], [10, 22, 7]},
          {20, [1], [10]},
          {22, [4, 4, 2], [10, 7, 9]}
        ] do
      m = msg(i)
      histories = m.trajectories ++ m.covariances ++ m.maneuvers
      assert Enum.map(histories, &Enum.count(&1.rows)) == counts
      assert Enum.map(histories, &tuple_size(Enum.at(&1.rows, 0))) == widths
      assert Enum.map(histories, &tuple_size(Enum.at(&1.rows, -1))) == widths
      assert m.header.creation_date == "2022-11-06T09:23:57"
      assert_in_delta elem(hd(Ocm.rows(hd(histories))), 1), 2854.5, 0.04
      if hd(counts) > 1, do: assert(elem(Enum.at(hd(histories).rows, -1), 1) == -1553.4)
      roundtrip(m)
    end

    for i <- [16, 20] do
      m = msg(i)
      assert m.metadata["UT1MUTC_AT_TZERO"] == 0.357
      assert m.user_defined.fields["USER_DEFINED_EARTH_MODEL"] == "WGS-84"
      assert m.physical.fields["WET_MASS"] == 100
      assert Ocm.effective_fields(m, m.physical)["OEB_PARENT_FRAME"] == "RSW_ROTATING"
      assert length(hd(m.trajectories).comments) == 2
      assert m.perturbations.fields["GM"] == 398_600.4415
      assert {:error, {:unconvertible_time_system, "UT1"}} = Ocm.epoch(m, 0.0)
    end

    m = msg(17)
    assert m.metadata["TIME_SYSTEM"] == "UTC"
    assert elem(Enum.at(hd(m.maneuvers).rows, -1), 1) == "CUBESAT_19"
    assert m.orbit_determination.fields["OBS_USED"] == 273
    assert elem(Enum.at(hd(msg(18).maneuvers).rows, -1), 6) == :off
    assert elem(Enum.at(hd(msg(19).covariances).rows, -1), 21) == 6.224444e-10
    assert msg(22).orbit_determination.fields["OD_ID"] == "OD #10059"
  end

  test "G-22 mixed collection" do
    input =
      source(22)
      |> String.replace(original(22), repaired(22))
      |> String.replace(
        "<maneuverParameters>",
        "<spacecraftParameters><MASS>100</MASS></spacecraftParameters><maneuverParameters>"
      )

    assert {:ok, [%Ccsds.Opm{}, %Ccsds.Omm{}, %Ccsds.Oem{}, m]} = Ccsds.decode_ndm(input)
    assert m == msg(22)
  end

  test "all table keys, five covariance orderings and both composition tables" do
    assert {:ok, xml} = Ocm.encode(OcmMaximal.message(), format: :xml)
    assert {:ok, m} = Ocm.decode(xml)
    roundtrip(m)
    assert length(m.covariances) == 5
    assert m.user_defined.fields["USER_DEFINED_NAME"] == "A & B"
    assert hd(m.maneuvers).fields["DC_REF_DIR"] == {1.0, 0.0, 0.0}
  end

  test "chunked push, stream, file and fold use identical events and bounded batches" do
    for fmt <- [:kvn, :xml] do
      {:ok, text} = Ocm.encode(msg(19), format: fmt)
      chunks = for <<c <- "\uFEFF" <> text>>, do: <<c>>
      events = Enum.to_list(Ocm.stream(chunks, batch_size: 2))

      assert [
               {:header, _},
               {:metadata, _},
               {:history_start, :trajectory, 0, _},
               {:rows, :trajectory, 0, [_, _]},
               {:rows, :trajectory, 0, [_, _]},
               {:history_end, :trajectory, 0, 4} | _
             ] = events

      assert {:ok, rev} = Ocm.reduce([text], [], &[&1 | &2], batch_size: 2)
      assert Enum.reverse(rev) == events

      assert {:ok, a} =
               Ocm.reduce(
                 chunks,
                 Ocm.Fields.config(),
                 &Orbital.Ccsds.Ndm.Comprehensive.Collector.event/2
               )

      assert Orbital.Ccsds.Ndm.Comprehensive.Collector.finish(a) == msg(19)
    end

    assert {:ok, m} = Ocm.decode_file("test/fixtures/ocm/g19.kvn")
    assert m == msg(19)
    assert {:error, :enoent} = Ocm.decode_file("test/fixtures/ocm/missing")
    assert_raise ParseError, fn -> Enum.to_list(Ocm.stream([@head, "TRAJ_START"])) end
    assert_raise ArgumentError, fn -> Ocm.Decoder.new(batch_size: 0) end
  end

  test "ordered sections, mandatory keys, units and comments" do
    assert {:ok, m} = Ocm.decode(@head)
    roundtrip(m)

    for s <- [
          String.replace(@head, "3.0", "2.0"),
          String.replace(@head, "META_STOP", "TIME_SYSTEM = UTC\nTIME_SYSTEM = UTC\nMETA_STOP"),
          String.replace(@head, "META_STOP", "COMMENT late\nMETA_STOP"),
          String.replace(@head, "META_STOP", "OWNER_URL = X\nMETA_STOP"),
          @head <> "PHYS_START\nPHYS_STOP\nPHYS_START\nPHYS_STOP",
          @head <> "PERT_START\nPERT_STOP\nPHYS_START\nPHYS_STOP",
          @head <> "OD_START\nOD_STOP",
          @head <> "PHYS_START\nWET_MASS = 1 [m]\nPHYS_STOP",
          @head <> "USER_START\nUSER_DEFINED_COMPOSITION_X = Y\nUSER_STOP",
          @head <> "META_START\nMETA_STOP",
          @head <> "TRAJ_START\nTRAJ_STOP",
          String.replace(original(20), "units=\"kg\"", "units=\"km\""),
          String.replace(original(20), "<trajLine>", "<covLine>"),
          String.replace(original(20), "</segment>", "<metadata/></segment>")
        ] do
      assert {:error, %ParseError{line: n, keyword: k}} = Ocm.decode(s)
      assert n && k
    end
  end

  test "clock, sequence and physical conditions" do
    meta = fn fields -> String.replace(@head, "META_STOP", fields <> "\nMETA_STOP") end
    assert {:error, %{keyword: "SCLK_OFFSET_AT_EPOCH"}} = Ocm.decode(meta.("TIME_SYSTEM = SCLK"))

    assert {:ok, m} =
             Ocm.decode(
               meta.("TIME_SYSTEM = SCLK\nSCLK_OFFSET_AT_EPOCH = 0\nSCLK_SEC_PER_SI_SEC = 1")
             )

    assert {:error, {:unconvertible_time_system, "SCLK"}} = Ocm.epoch(m, 1.0)
    assert {:ok, _} = Ocm.decode(meta.("NEXT_LEAP_EPOCH = 2016-12-31T23:59:60"))
    phys = "PHYS_START\nOEB_Q1 = 0\nOEB_Q2 = 0\nOEB_Q3 = 0\nOEB_QC = -999\nPHYS_STOP"
    assert {:ok, _} = Ocm.decode(meta.("OCM_DATA_ELEMENTS = PHYS") <> phys)

    for t <- [
          meta.("OCM_DATA_ELEMENTS = ORB") <> phys,
          meta.("OCM_DATA_ELEMENTS = PHYS"),
          @head <> String.replace(phys, "-999", "-1"),
          @head <> String.replace(phys, "OEB_Q1 = 0\n", "")
        ] do
      assert {:error, %ParseError{}} = Ocm.decode(t)
    end
  end

  test "line caps and epoch ordering apply even across batches" do
    assert {:ok, _} = Ocm.decode(original(19))

    assert {:error, %{reason: :invalid_line}} =
             Ocm.decode(@head <> String.duplicate(" ", 1_048_577))

    for row <- [@row, "-1 1 2 3 4 5 6", "2017-01-01T00:00:00 1 2 3 4 5 6", "1 1 2 3"] do
      assert {:error, %ParseError{segment: 0, line: 9}} =
               Ocm.decode(traj(@row <> "\n" <> row), batch_size: 1)
    end

    for fields <- [
          "TRAJ_TYPE = NOPE",
          "TRAJ_UNITS = [km]",
          "USEABLE_START_TIME = -1",
          "USEABLE_STOP_TIME = 2017-01-01T00:00:00",
          "ORB_REVNUM_BASIS = 2"
        ] do
      assert {:error, %ParseError{}} = Ocm.decode(traj(@row, fields <> "\n"))
    end

    assert {:ok, m} = Ocm.decode(traj(@row, "INTERPOLATION = HERMITE\nORB_REVNUM = 1\n"))
    f = Ocm.effective_fields(m, hd(m.trajectories))
    assert f["INTERPOLATION_DEGREE"] == 3 and f["ORB_REVNUM_BASIS"] == 0
    assert {:error, :unresolved_frame} = Ocm.states(m, 0)
  end

  test "maneuver composition, deployment and duty windows" do
    for c <- [
          "THR_X,TIME_RELATIVE",
          "TIME_RELATIVE,TIME_ABSOLUTE",
          "TIME_RELATIVE,THR_X,THR_X",
          "TIME_RELATIVE,DEPLOY_MASS",
          "TIME_RELATIVE,UNKNOWN",
          "TIME_RELATIVE,THR_X,DEPLOY_ID",
          "TIME_ABSOLUTE,DV_X"
        ] do
      assert {:error, %ParseError{}} = Ocm.decode(man(c, "0 1"))
    end

    assert {:error, %{keyword: "DEPLOY_MASS"}} =
             Ocm.decode(String.replace(repaired(17), "-1.0 5.0", "1.0 5.0"))

    assert {:error, %{keyword: "MAN_UNITS"}} =
             Ocm.decode(man("TIME_RELATIVE,THR_X", "0 1", "MAN_UNITS = [s]\n"))

    dc =
      "DC_TYPE = TIME\nDC_WIN_OPEN = 0\nDC_WIN_CLOSE = 10\nDC_EXEC_START = 1\nDC_EXEC_STOP = 9\nDC_REF_TIME = 1\nDC_TIME_PULSE_DURATION = 1\nDC_TIME_PULSE_PERIOD = 2\n"

    for bad <- [
          String.replace(dc, "TIME\n", "TIME_AND_ANGLE\n"),
          String.replace(dc, "START = 1", "START = -1"),
          String.replace(dc, "STOP = 9", "STOP = 11"),
          String.replace(dc, "PERIOD = 2", "PERIOD = 0"),
          String.replace(dc, "DC_REF_TIME = 1\n", "")
        ] do
      assert {:error, %ParseError{}} = Ocm.decode(man("TIME_RELATIVE,THR_X", "0 1", bad))
    end

    assert {:ok, _} = Ocm.decode(man("TIME_RELATIVE,THR_X", "0 1", dc))
  end

  test "relative seconds and impulse midpoints count the inserted second" do
    assert {:ok, m} = Ocm.decode(man("TIME_RELATIVE,MAN_DURA,DV_X,DV_Y,DV_Z", "0 2 1 0 0"))
    assert {:ok, start} = Ocm.epoch(m, 0.0)
    assert {:ok, leap} = Ocm.epoch(m, "2016-12-31T23:59:60")
    assert {:ok, stop} = Ocm.epoch(m, "2017-01-01T00:00:00")
    assert Epoch.diff(stop, start) == 2
    assert {:ok, ^stop} = Ocm.epoch(m, 2.0)
    assert {:ok, [%ImpulsiveBurn{epoch: ^leap, axes: :tnw}]} = Ocm.burns(m, 0)
    assert {:error, :unsupported_maneuver_representation} = Ocm.burns(msg(17), 0)
    assert {:error, :unsupported_maneuver_representation} = Ocm.burns(msg(18), 0)
  end

  test "Orekit generated and re-parsed histories agree in SI units" do
    for ext <- ["kvn", "xml"] do
      path = "test/fixtures/orekit/generated/ocm." <> ext
      encoded = String.replace(path, "generated", "encoded")
      assert {:ok, m} = Ocm.decode_file(path)
      assert {:ok, rounded} = Ocm.decode_file(encoded)
      [cart, kep] = m.trajectories
      [^cart, rounded_kep] = rounded.trajectories
      [original] = Ocm.rows(kep)
      [output] = Ocm.rows(rounded_kep)
      assert_in_delta elem(original, 4), 30.0, 4.0e-15
      assert output == put_elem(original, 4, 30.0)
      assert %{rounded | trajectories: m.trajectories} == m
      assert {:ok, bytes} = Ocm.encode(m, format: String.to_existing_atom(ext))
      assert bytes == File.read!(encoded)
      summary = JSON.decode!(File.read!(path <> ".json"))
      assert summary == JSON.decode!(File.read!(encoded <> ".json"))
      assert {:ok, [s, _]} = Ocm.states(m, 0)
      assert elem(s.position_km, 0) * 1000 == summary["x_m"]
      assert {:error, :gm_required} = Ocm.states(m, 1)
      assert {:ok, [_]} = Ocm.states(m, 1, gm: 398_600.4415)
      assert elem(Enum.at(Enum.at(m.trajectories, 1).rows, 0), 1) * 1000 == summary["a_m"]
      assert {:ok, [{_, [[_, _, xz] | _]}]} = Ocm.covariances(m, 0)
      assert xz * 1_000_000 == summary["xz_m2"]
      assert {:ok, [%FiniteBurn{axes: :rtn, thrust_n: thrust}]} = Ocm.burns(m, 0)
      assert thrust == summary["thrust_n"] * 0.95
      assert elem(hd(List.last(m.maneuvers).rows), 2) * 1000 == summary["release_m_s"]
    end
  end

  test "Earth J2000, Keplerian conversion and unsupported states" do
    assert {:ok, [s | _]} = Ocm.states(msg(18), 1)
    assert s.frame == Frame.earth_inertial_j2000()
    assert_in_delta elem(s.position_km, 0), 382.182365, 1.0e-6
    assert {:ok, "EME2000"} = Ccsds.Frame.earth_label(s.frame)
    assert {:ok, m} = Ocm.decode(traj(@row, "ORB_AVERAGING = BROUWER\n"))
    assert {:error, {:mean_elements, "BROUWER"}} = Ocm.states(m, 0)
    assert {:ok, m} = Ocm.decode(traj("0 1 2 3", "TRAJ_TYPE = CARTP\n"))
    assert {:error, {:unsupported_element_set, "CARTP"}} = Ocm.states(m, 0)
    assert {:error, :unknown_history} = Ocm.states(m, -1)
  end

  defp cov(type, order, values),
    do: @head <> "COV_START\nCOV_TYPE = #{type}\nCOV_ORDERING = #{order}\n0 #{values}\nCOV_STOP"

  test "covariance triangle, redundant correlations, eigenvectors and Cartesian adapter" do
    for {order, data} <- [
          {"LTM", "1 2 4 3 5 6"},
          {"UTM", "1 2 3 4 5 6"},
          {"FULL", "1 2 3 2 4 5 3 5 6"},
          {"LTMWCC", "1 0 0 2 4 0 3 5 6"},
          {"UTMWCC", "1 2 3 0 4 5 0 0 6"}
        ] do
      assert {:ok, m} = Ocm.decode(cov("CARTP", order, data))

      assert {:ok, [{+0.0, [[1.0, 2.0, 3.0], [2.0, 4.0, 5.0], [3.0, 5.0, 6.0]]}]} =
               Ocm.covariances(m, 0)

      assert {:error, %{reason: :invalid_row_width}} =
               Ocm.decode(cov("CARTP", order, data <> " 0"))
    end

    for {type, count} <- [{"SIG3EIGVEC3", 12}, {"TSIG3EIGVEC3", 13}] do
      assert {:ok, m} = Ocm.decode(cov(type, "LTM", Enum.join(1..count, " ")))
      assert {:ok, [{_, {sigmas, [_, _, _]}}]} = Ocm.covariances(m, 0)
      assert tuple_size(sigmas) == count - 9
    end

    assert {:error, %{keyword: "COV_TYPE"}} = Ocm.decode(cov("UNKNOWN", "LTM", "1"))
    assert {:ok, m} = Ocm.decode(cov("CARTPV", "LTM", Enum.join(1..21, " ")))
    assert {:ok, [%Covariance{epoch: epoch, values: v}]} = Ocm.cartesian_covariances(m, 0)
    assert is_binary(epoch) and tuple_size(v) == 21 and elem(v, 20) == 21
  end

  test "writer rejects model errors before emitting bytes" do
    m = msg(15)
    b = hd(m.trajectories)

    assert {:error, %{reason: :invalid_row_width}} =
             Ocm.encode(%{m | trajectories: [%{b | rows: [{0.0, 1.0}]}]})

    assert {:error, %{reason: :invalid_character}} =
             Ocm.encode(%{m | comments: ["bad\nMETA_STOP"]})
  end

  test "the encoder rejects relative times which collapse at wire precision" do
    {:ok, m} = Ocm.decode(traj("0.3 1 2 3 4 5 6\n0.30000000000000004 1 2 3 4 5 6"))

    for fmt <- [:kvn, :xml] do
      assert {:error, %{reason: :non_increasing_time}} = Ocm.encode(m, format: fmt)
    end
  end

  test "the sixteen-digit limit covers fields, vectors, time offsets and history values" do
    v = 0.1 + 0.2
    assert {:ok, m} = Ocm.decode(traj(@row))
    block = %{hd(m.trajectories) | rows: [{v, v, 2.0, 3.0, 4.0, 5.0, 6.0}]}

    m = %{
      m
      | trajectories: [block],
        metadata: Map.merge(m.metadata, %{"START_TIME" => v, "UT1MUTC_AT_TZERO" => v})
    }

    for fmt <- [:kvn, :xml] do
      assert {:ok, text} = Ocm.encode(m, format: fmt)
      refute text =~ Float.to_string(v)
      assert {:ok, decoded} = Ocm.decode(text)
      [{t, x, _, _, _, _, _}] = Ocm.rows(hd(decoded.trajectories))

      for value <- [t, x, decoded.metadata["START_TIME"], decoded.metadata["UT1MUTC_AT_TZERO"]] do
        assert_in_delta value, v, 5.551115123125783e-17
      end

      assert {:ok, with_vector} =
               Ocm.decode(man("TIME_RELATIVE,DV_X", "0 1", "DC_REF_DIR = #{v} 0 1\n"))

      assert {:ok, encoded} = Ocm.encode(with_vector, format: fmt)
      refute encoded =~ Float.to_string(v)
    end
  end

  test "trajectory and covariance bases are suggestions in KVN and restricted in XML" do
    for {key, section} <- [{"TRAJ_BASIS", "TRAJ_START"}, {"COV_BASIS", "COV_START"}] do
      source = String.replace(repaired(19), key <> " = PREDICTED", key <> " = LOCAL")
      assert source =~ section
      assert {:ok, m} = Ocm.decode(source)
      assert {:ok, kvn} = Ocm.encode(m)
      assert kvn =~ key <> " = LOCAL"
      assert {:error, %{keyword: ^key}} = Ocm.encode(m, format: :xml)
      assert {:ok, xml} = Ocm.encode(msg(19), format: :xml)

      assert {:error, %{keyword: ^key}} =
               Ocm.decode(String.replace(xml, "<#{key}>PREDICTED", "<#{key}>LOCAL"))
    end
  end

  test "plain orbit-relative axes are unambiguous only for impulses" do
    for {label, axes} <- [{"RTN", :rtn}, {"RSW", :rtn}, {"RIC", :rtn}, {"TNW", :tnw}] do
      fields = "MAN_REF_FRAME = #{label}\n"
      assert {:ok, m} = Ocm.decode(man("TIME_RELATIVE,DV_X,DV_Y,DV_Z", "0 1 2 3", fields))
      assert {:ok, [%ImpulsiveBurn{axes: ^axes}]} = Ocm.burns(m, 0)

      assert {:ok, m} =
               Ocm.decode(
                 man("TIME_RELATIVE,MAN_DURA,THR_X,THR_Y,THR_Z,THR_ISP", "0 5 1 2 3 250", fields)
               )

      assert {:error, :unsupported_maneuver_frame} = Ocm.burns(m, 0)
    end
  end

  test "spacecraft clocks have a civil UTC origin and positive clock rate" do
    input =
      @head
      |> String.replace("23:59:59", "23:59:60")
      |> String.replace(
        "META_STOP",
        "TIME_SYSTEM = SCLK\nSCLK_OFFSET_AT_EPOCH = 0\nSCLK_SEC_PER_SI_SEC = 1\nMETA_STOP"
      )

    assert {:ok, _} = Ocm.decode(input)

    assert {:error, %{keyword: "SCLK_SEC_PER_SI_SEC"}} =
             Ocm.decode(String.replace(input, "SI_SEC = 1", "SI_SEC = 0"))
  end
end
