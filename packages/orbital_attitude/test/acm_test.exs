defmodule Orbital.Attitude.AcmTest do
  use ExUnit.Case, async: true
  alias Orbital.Attitude.{Acm, Profile}
  alias Orbital.Ccsds
  alias Orbital.Ccsds.Ndm.Comprehensive.Block
  alias Orbital.Foundation.{Quaternion, Frame, Vector3}

  test "profile samples survive scalar-last and spatial to body rate conversion" do
    q = {0.8, 0.0, 0.0, 0.6}
    w = {1.0, 2.0, 3.0}
    next = Quaternion.multiply(Quaternion.increment(w), q)
    profile = Profile.new!(Frame.gcrf(), :tai, [Profile.sampled([{0.0, q, w}, {1.0, next, w}])])

    rows =
      for t <- [0.0, 1.0] do
        {:ok, s} = Profile.evaluate(profile, nil, t)
        {a, b, c, d} = s.quaternion
        {x, y, z} = Profile.body_rate(s)
        {t, b, c, d, a, x, y, z}
      end

    fields = %{
      "REF_FRAME_A" => "GCRF",
      "REF_FRAME_B" => "SC_BODY_1",
      "NUMBER_STATES" => 7,
      "ATT_TYPE" => "QUATERNION",
      "RATE_TYPE" => "ANGVEL"
    }

    b = %Block{kind: :attitude, fields: fields, rows: rows}
    epoch = "2000-01-01T12:00:00"

    m = %Ccsds.Acm{
      header: %Ccsds.Header{version: "2.0", creation_date: epoch, originator: "TEST"},
      metadata: %{"OBJECT_NAME" => "TEST", "TIME_SYSTEM" => "TAI", "EPOCH_TZERO" => epoch},
      attitudes: [b]
    }

    for format <- [:kvn, :xml] do
      {:ok, bytes} = Ccsds.Acm.encode(m, format: format)
      assert {:ok, p} = Acm.decode(bytes)
      assert {p.frame, p.time_scale} == {profile.frame, :tai}

      for t <- [0.0, 0.5, 1.0] do
        {:ok, a} = Profile.evaluate(profile, nil, t)
        {:ok, b} = Profile.evaluate(p, nil, t)

        assert Vector3.norm(Vector3.subtract(a.angular_velocity_deg_s, b.angular_velocity_deg_s)) <
                 1.0e-12

        for {x, y} <- Enum.zip(Tuple.to_list(a.quaternion), Tuple.to_list(b.quaternion)),
            do: assert_in_delta(x, y, 1.0e-14)
      end
    end

    for {key, v, error} <- [
          {"REF_FRAME_A", "LVLH", :unsupported_reference_frame},
          {"REF_FRAME_B", "EME2000", :unsupported_body_frame},
          {"RATE_TYPE", "GYRO_BIAS", :angular_velocity_required}
        ] do
      other = %{b | fields: Map.put(fields, key, v)}
      assert {:error, ^error} = Acm.from_message(%{m | attitudes: [b, other]}, 1)
    end
  end

  test "UTC relative and absolute samples agree on a continuous TAI timeline across a leap" do
    labels = ~w(2016-12-31T23:59:59 2016-12-31T23:59:60 2017-01-01T00:00:00)
    {:ok, origin} = Ccsds.Epoch.to_tai(hd(labels))
    start = Orbital.Foundation.Epoch.to_seconds(origin)

    for tags <- [labels, [0.0, 1.0, 2.0]] do
      rows = Enum.map_join(tags, "\n", &"#{&1} 0 0 0 1 0 0 0")

      bytes = """
      CCSDS_ACM_VERS = 2.0
      CREATION_DATE = 2016-12-31T12:00:00
      ORIGINATOR = TEST
      META_START
      OBJECT_NAME = TEST
      TIME_SYSTEM = UTC
      EPOCH_TZERO = 2016-12-31T23:59:59
      META_STOP
      ATT_START
      REF_FRAME_A = EME2000
      REF_FRAME_B = SC_BODY_1
      NUMBER_STATES = 7
      ATT_TYPE = QUATERNION
      RATE_TYPE = ANGVEL
      #{rows}
      ATT_STOP
      """

      assert {:ok, %{time_scale: :tai, frame: frame, segments: [segment]}} = Acm.decode(bytes)
      assert frame == Frame.earth_inertial_j2000()
      assert Profile.sample_epochs(segment) == [start, start + 1, start + 2]
    end
  end
end
