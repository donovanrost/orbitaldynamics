defmodule Orbital.Ccsds.GnssTest do
  use ExUnit.Case, async: true
  alias Orbital.Ccsds.{Aem, Apm, Epoch, Oem, ParseError, Tdm}
  @systems [{"GALILEO", :galileo}, {"BEIDOU", :beidou}, {"GLONASS", :glonass}]

  defp round_trip(codec, bytes) do
    assert {:ok, msg} = codec.decode(bytes)

    for format <- [:kvn, :xml] do
      assert {:ok, encoded} = codec.encode(msg, format: format)
      assert {:ok, ^msg} = codec.decode(encoded)
    end

    msg
  end

  test "navigation system keywords preserve OEM and attitude labels" do
    for {system, scale} <- @systems,
        {codec, path} <- [{Oem, "g13.kvn"}, {Apm, "adm/v2-apm1.kvn"}, {Aem, "adm/v2-aem1.kvn"}] do
      bytes =
        File.read!(Path.join([__DIR__, "fixtures", path]))
        |> String.replace("= UTC", "= " <> system)

      msg = round_trip(codec, bytes)

      for segment <- msg.segments do
        assert segment.metadata["TIME_SYSTEM"] == system

        assert {:ok, %{scale: ^scale}} =
                 Epoch.to_epoch(segment.metadata["START_TIME"] || segment.epoch, system)
      end
    end

    for label <- ~w(GAL GST BDT GLO), do: assert({:error, _} = Epoch.resolve_scale(label))
  end

  defp segment(system, t) do
    """
    META_START
    OBJECT_NAME = TEST
    OBJECT_ID = 1996-001A
    REF_FRAME_A = EME2000
    REF_FRAME_B = SC_BODY_1
    TIME_SYSTEM = #{system}
    START_TIME = #{t}
    STOP_TIME = #{t}
    ATTITUDE_TYPE = QUATERNION
    META_STOP
    DATA_START
    #{t} 0 0 0 1
    DATA_STOP
    """
  end

  test "mixed AEM boundaries compare in TAI through an insertion at decimal precision" do
    header = "CCSDS_AEM_VERS = 2.0\nCREATION_DATE = 2017-01-02T00:00:00\nORIGINATOR = TEST\n"
    a = segment("GALILEO", "2017-01-01T00:00:17.0000000000000001")
    b = segment("GLONASS", "2017-01-01T02:59:60.0000000000000002")
    c = segment("BEIDOU", "2017-01-01T00:00:03.0000000000000003")
    round_trip(Aem, header <> a <> b <> c)

    for pair <- [b <> a, c <> b] do
      assert {:error, %ParseError{reason: :invalid_span}} = Aem.decode(header <> pair)
    end
  end

  test "TDM observations use the segment system and bounds stay UTC" do
    for {system, scale} <- @systems do
      label = if scale == :glonass, do: "2017-01-01T02:59:60", else: "2017-01-01T00:00:00"

      bytes = """
      CCSDS_TDM_VERS = 2.0
      CREATION_DATE = 2017-01-02T00:00:00Z
      ORIGINATOR = TEST
      META_START
      TIME_SYSTEM = #{system}
      PARTICIPANT_1 = TEST
      START_TIME = 2016-12-31T23:59:60Z
      STOP_TIME = 2017-01-01T00:00:01Z
      META_STOP
      DATA_START
      RANGE = #{label} 1
      DATA_STOP
      """

      [seg] = round_trip(Tdm, bytes).segments

      if scale == :glonass do
        assert {:error, :unrepresentable_utc_leap_second} = Tdm.to_epoch(seg, label)
        assert {:ok, %{scale: :glonass}} = Tdm.to_epoch(seg, "2017-01-01T03:00:00")

        assert {:error, %ParseError{keyword: "START_TIME"}} =
                 Tdm.decode(String.replace(bytes, "2016-12-31T23:59:60Z", label))

        assert Epoch.elapsed("2017-01-01T03:00:00", "2017-01-01T02:59:59", system) == {:ok, 2.0}
      else
        assert {:ok, %{scale: ^scale}} = Tdm.to_epoch(seg, label)
      end
    end
  end
end
