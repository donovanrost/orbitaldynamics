defmodule Orbital.Ccsds.AdmTest do
  use ExUnit.Case, async: true
  alias Orbital.Ccsds
  alias Orbital.Ccsds.{Aem, Apm, ParseError, Adm.Segment}
  alias Orbital.Foundation.{Quaternion, Vector3}
  @fixtures Path.join(__DIR__, "fixtures/adm")
  defp fixture(name), do: File.read!(Path.join(@fixtures, name))

  defp read!(name) do
    {:ok, msg} = Ccsds.decode(fixture(name))
    msg
  end

  for path <-
        Path.wildcard(Path.join(@fixtures, "*.{xml,kvn}")) -- [Path.join(@fixtures, "g12.xml")] do
    name = Path.basename(path)

    test "#{name} preserves header, segments, comments and samples in KVN and XML" do
      m = read!(unquote(name))

      for fmt <- [:kvn, :xml] do
        assert {:ok, data} = m.__struct__.encode_to_iodata(m, format: fmt)
        bytes = IO.iodata_to_binary(data)
        assert {:ok, ^m} = m.__struct__.decode(bytes)
      end
    end
  end

  test "combined Annex G example locates unsupported ACM after the two supported members" do
    bytes = fixture("g12.xml")

    assert {:error, %ParseError{reason: :unsupported_message, keyword: "acm"}} =
             Ccsds.decode_ndm(bytes)

    assert {:ok, [%Apm{}, %Aem{}]} =
             Ccsds.decode_ndm(Regex.replace(~r/<acm\b.*<\/acm>/s, bytes, ""))
  end

  test "legacy repeated axes and unpaired rates retain their ordering and ambiguity" do
    for {name, orientation} <- [{"v1-apm5.kvn", false}, {"v1-apm6.kvn", true}] do
      s = hd(read!(name).segments)
      assert {:ok, %{blocks: [_, euler]}} = Apm.attitude(s)
      assert euler.rate == :ambiguous
      assert is_tuple(euler.q_b_to_a) == orientation

      if orientation do
        assert Enum.filter(euler.block.fields, fn {k, _} -> k == "Y_ANGLE" end) == [
                 {"Y_ANGLE", -26.78},
                 {"Y_ANGLE", 144.1}
               ]
      end
    end
  end

  test "successive APM attitudes in different frames stay independent" do
    assert {:ok, %{blocks: [a, b, inertia, man]}} =
             Apm.attitude(hd(read!("v2-apm3.kvn").segments))

    assert {a.frame_a, b.frame_a, inertia.type, man.type} ==
             {"ITRF1997", "ICRF", "INERTIA", "MAN"}
  end

  test "quaternion scalar position and reversed v1 direction yield the same F2 rotation" do
    h = :math.sqrt(0.5)

    for {dir, placement, values} <- [
          {"A2B", "LAST", [0, 0, h, h]},
          {"B2A", "FIRST", [h, 0, 0, -h]}
        ] do
      {q, :unavailable} =
        view("QUATERNION", values, %{"ATTITUDE_DIR" => dir, "QUATERNION_TYPE" => placement})

      assert_vector(Quaternion.rotate(q, {1, 0, 0}), {0, 1, 0})
      assert_vector(Quaternion.rotate(Quaternion.inverse(q), {1, 0, 0}), {0, -1, 0})
    end
  end

  test "quaternion derivatives match vector finite differences with both legacy directions" do
    q = {0.5, 0.5, -0.5, 0.5}
    dot = {-0.05, 0.13, 0.09, 0.01}

    for dir <- ~w(A2B B2A) do
      {active, {:derived, _, rate}} =
        view("QUATERNION/DERIVATIVE", Tuple.to_list(q) ++ Tuple.to_list(dot), %{
          "ATTITUDE_DIR" => dir,
          "QUATERNION_TYPE" => "FIRST"
        })

      axis = {0.0, 1.0, 0.0}
      dt = 1.0e-5

      [left, right] =
        for sign <- [-1, 1] do
          perturbed =
            Enum.zip_with(Tuple.to_list(q), Tuple.to_list(dot), &(&1 + sign * dt * &2))
            |> Quaternion.new!()

          Quaternion.rotate(
            if(dir == "B2A", do: Quaternion.inverse(perturbed), else: perturbed),
            axis
          )
        end

      assert_vector(
        Vector3.scale(Vector3.subtract(right, left), 0.5 / dt),
        Vector3.cross(Vector3.scale(rate, :math.pi() / 180), Quaternion.rotate(active, axis)),
        3.0e-11
      )
    end
  end

  test "all historical AEM families round trip in both encodings" do
    msg = read!("v1-aem1.kvn")
    s = hd(msg.segments)
    base = Map.drop(s.metadata, ~w(QUATERNION_TYPE INTERPOLATION_METHOD INTERPOLATION_DEGREE))

    for {type, count, fields} <- [
          {"QUATERNION", 4, %{"QUATERNION_TYPE" => "FIRST"}},
          {"QUATERNION/DERIVATIVE", 8, %{"QUATERNION_TYPE" => "LAST"}},
          {"QUATERNION/RATE", 7, %{"QUATERNION_TYPE" => "LAST", "RATE_FRAME" => "REF_FRAME_A"}},
          {"EULER_ANGLE", 3, %{"EULER_ROT_SEQ" => "313"}},
          {"EULER_ANGLE/RATE", 6, %{"EULER_ROT_SEQ" => "313", "RATE_FRAME" => "REF_FRAME_B"}},
          {"SPIN", 4, %{}},
          {"SPIN/NUTATION", 7, %{}}
        ] do
      m = Map.merge(Map.put(base, "ATTITUDE_TYPE", type), fields)
      row = List.to_tuple([m["START_TIME"] | Enum.map(1..count, &(&1 / 10))])
      modified = %{msg | segments: [%{s | metadata: m, samples: [row]}]}

      for f <- [:kvn, :xml] do
        assert {:ok, bytes} = Aem.encode(modified, format: f)
        assert {:ok, ^modified} = Aem.decode(bytes)
      end
    end
  end

  test "Annex F3.2 passive XYZ matrix maps A coordinates into B" do
    angles = [23.0, -37.0, 71.0]
    [x, y, z] = Enum.map(angles, &(&1 * :math.pi() / 180))

    {sx, cx, sy, cy, sz, cz} =
      {:math.sin(x), :math.cos(x), :math.sin(y), :math.cos(y), :math.sin(z), :math.cos(z)}

    # Columns of Rz(passive) Ry(passive) Rx(passive) in Annex F3.2.
    columns = [
      {cy * cz, -cy * sz, sy},
      {sx * sy * cz + cx * sz, cx * cz - sx * sy * sz, -sx * cy},
      {sx * sz - cx * sy * cz, sx * cz + cx * sy * sz, cx * cy}
    ]

    {q, _} = view("EULER_ANGLE", angles, %{"EULER_ROT_SEQ" => "XYZ"})

    for {axis, column} <- Enum.zip([{1, 0, 0}, {0, 1, 0}, {0, 0, 1}], columns),
        do: assert_vector(Quaternion.rotate(Quaternion.inverse(q), axis), column)
  end

  test "v1 Euler angles remain usable with a RATE_FRAME and no rate components" do
    input = Regex.replace(~r/^[XYZ]_RATE.*\n/m, fixture("v1-apm6.kvn"), "")
    {:ok, msg} = Apm.decode(input)
    {:ok, %{blocks: [_, b]}} = Apm.attitude(hd(msg.segments))
    assert b.rate == :unavailable

    assert_vector(
      Quaternion.rotate(b.q_b_to_a, {1, 0, 0}),
      Quaternion.rotate(Quaternion.from_euler("YXY", {-26.78, 46.26, 144.10}), {1, 0, 0})
    )
  end

  test "legacy frame labels and comment whitespace survive format exchange" do
    for k <- ~w(ITRF-93 ITRF-97 TOD J2000 GTOD ICRF EME2000 TEME MOD),
        do: assert(Orbital.Ccsds.Adm.Attitude.classify(k) == :celestial)

    for k <- ~w(LVLH RTN QSW TNW NTW RSW),
        do: assert(Orbital.Ccsds.Adm.Attitude.classify(k) == :orbit_relative)

    input =
      String.replace(
        fixture("g10.xml"),
        "Attitude state quaternion",
        "  Attitude state quaternion  "
      )

    {:ok, msg} = Apm.decode(input)
    assert "  Attitude state quaternion  " in hd(msg.segments).data_comments
    {:ok, kvn} = Apm.encode(msg)
    assert {:ok, ^msg} = Apm.decode(kvn)
  end

  test "version-specific cross-segment time scale checks" do
    for {v, expected} <- [{"1", :error}, {"2", :ok}] do
      [first, second] = String.split(fixture("v#{v}-aem1.kvn"), "DATA_STOP", parts: 2)

      assert {^expected, _} =
               Aem.decode(first <> "DATA_STOP" <> String.replace(second, "UTC", "TDB"))
    end
  end

  test "Annex F spin axis and momentum model at epoch" do
    {q, {:derived, "EME2000", omega}} = view("SPIN/NUTATION_MOM", [0, 80, 45, 1, 0, 70, 0.01])

    for {got, want} <- Enum.zip(Tuple.to_list(q), [0.3812, 0.0805, 0.0334, 0.9204]),
        do: assert_in_delta(got, want, 5.0e-5)

    axis = Quaternion.rotate(q, {0, 0, 1})
    assert_in_delta(elem(axis, 0), 0.1736, 5.0e-5)

    assert_vector(
      omega,
      Vector3.add(
        axis,
        {0.01 * :math.cos(70 * :math.pi() / 180), 0, 0.01 * :math.sin(70 * :math.pi() / 180)}
      )
    )
  end

  test "intrinsic Euler derivatives match central differences of all three rotating axes" do
    for seq <- ["XYZ", "ZYX", "ZXZ"] do
      angles = [21.0, 44.0, -73.0]
      rates = [0.7, -1.2, 3.4]

      {q, {:derived, _, omega}} =
        view("EULER_ANGLE/DERIVATIVE", angles ++ rates, %{"EULER_ROT_SEQ" => seq})

      dt = 1.0e-4

      for axis <- [{1, 0, 0}, {0, 1, 0}, {0, 0, 1}] do
        [minus, plus] =
          for sign <- [-1, 1] do
            theta = Enum.zip_with(angles, rates, &(&1 + sign * dt * &2)) |> List.to_tuple()
            Quaternion.rotate(Quaternion.from_euler(seq, theta), axis)
          end

        derivative = Vector3.scale(Vector3.subtract(plus, minus), 0.5 / dt)

        assert_vector(
          derivative,
          Vector3.cross(Vector3.scale(omega, :math.pi() / 180), Quaternion.rotate(q, axis)),
          1.0e-10
        )
      end
    end

    refute Quaternion.from_euler("XYZ", {20, 40, 60}) ==
             Quaternion.from_euler("ZYX", {20, 40, 60})
  end

  test "reported rate frame, metadata and unknown frame labels survive" do
    s = hd(read!("g13.xml").segments |> Enum.drop(2))

    assert {:ok,
            %{
              samples: [{_, _, {:reported, "J2000", _}}],
              frame_a_class: :spacecraft_body,
              frame_b_class: :celestial
            }} = Aem.attitude(s)

    meta = s.metadata |> Map.delete("ANGVEL_FRAME") |> Map.put("REF_FRAME_A", "CUSTOM")

    assert {:ok, %{samples: [{_, _, {:reported, :unspecified, _}}], frame_a_class: :unknown}} =
             Aem.attitude(%{s | metadata: meta})

    assert {:ok, %{interpolation_method: "hermite", interpolation_degree: "7"}} =
             Aem.attitude(%{hd(read!("v2-aem1.kvn").segments) | samples: []})
  end

  test "reported angular velocity components depend on the declared frame" do
    q = [0.5, -0.5, 0.5, 0.5]

    {rotation, {:reported, "SC_BODY_1", body}} =
      view("QUATERNION/ANGVEL", q ++ [0.12, -0.34, 0.56], %{"ANGVEL_FRAME" => "REF_FRAME_B"})

    {^rotation, {:reported, "EME2000", external}} =
      view("QUATERNION/ANGVEL", q ++ [0.34, -0.56, 0.12], %{"ANGVEL_FRAME" => "REF_FRAME_A"})

    assert_vector(Quaternion.rotate(rotation, body), external)
  end

  test "invalid norm is limited to the view" do
    for w <- [0.0, 0.9, 1.01, 1.0e300] do
      s = hd(read!("g13.xml").segments)

      assert {:error, %ParseError{reason: :invalid_norm}} =
               Aem.attitude(%{s | samples: [{"epoch", 0, 0, 0, w}]})
    end
  end

  test "strict KVN reports location for header, sequence, units, row and section errors" do
    inputs = [
      {"v2-apm1.kvn", "REF_FRAME_A", "Q_FRAME_A"},
      {"v2-apm2.kvn", "YXY", "YYZ"},
      {"v2-apm2.kvn", "[deg]", "[rad]"},
      {"v1-aem1.kvn", "QUATERNION_TYPE       = LAST", "QUATERNION_TYPE = WRONG"},
      {"v2-aem1.kvn", "1996-11-28T22:08:04.5555", "1996-11-28T22:08:03.5555"},
      {"v2-aem1.kvn", "0.56748", "0.56748 [deg]"},
      {"v2-apm2.kvn", "ANGLE_2    =", "COMMENT late\nANGLE_2 ="},
      {"v2-apm2.kvn", "ANGLE_3    =", "ANGLE_1 ="},
      {"v2-apm1.kvn", "QUAT_STOP", "SPIN_STOP"},
      {"v2-apm1.kvn", "ORIGINATOR", "\tORIGINATOR"},
      {"v2-apm1.kvn", "COMMENT     GEOCENTRIC",
       "COMMENT " <> String.duplicate("a", 255) <> " GEOCENTRIC"}
    ]

    for {name, from, to} <- inputs do
      bytes = fixture(name)
      assert String.contains?(bytes, from)
      assert {:error, %ParseError{line: l}} = Ccsds.decode(String.replace(bytes, from, to))
      assert is_integer(l)
    end
  end

  test "v2 spin requires exactly one complete nutation or momentum trio" do
    m = read!("v2-apm2.kvn")
    s = hd(m.segments)

    b = %Orbital.Ccsds.Adm.Block{
      type: "SPIN",
      fields:
        Enum.zip(~w(REF_FRAME_A REF_FRAME_B SPIN_ALPHA SPIN_DELTA SPIN_ANGLE SPIN_ANGLE_VEL), [
          "EME2000",
          "SC_BODY_1",
          0,
          80,
          45,
          1
        ])
    }

    for {extra, valid} <- [
          {[], false},
          {[{"NUTATION", 12}], false},
          {Enum.zip(~w(NUTATION NUTATION_PER NUTATION_PHASE), [2, 3, 4]), true}
        ] do
      result = Apm.encode(%{m | segments: [%{s | blocks: [%{b | fields: b.fields ++ extra}]}]})
      assert match?({:ok, _}, result) == valid
    end
  end

  test "pinned Orekit reader and writer exchange in both versions, formats and endpoint orders" do
    truth = fixture("orekit/reference.json") |> JSON.decode!()

    for {name, ref} <- truth, ext <- ~w(xml kvn) do
      msg = read!("orekit/#{name}.#{ext}")
      s = hd(msg.segments)

      {q, rate} =
        case msg do
          %Aem{} ->
            {:ok, %{samples: [{_, q, r} | _]}} = Aem.attitude(s)
            {q, r}

          %Apm{} ->
            {:ok, %{blocks: [b]}} = Apm.attitude(s)
            {b.q_b_to_a, b.rate}
        end

      body_a = String.ends_with?(name, "body-a")
      external_to_body = if body_a, do: q, else: Quaternion.inverse(q)
      {:derived, _, w} = rate

      body_spin =
        if body_a, do: Vector3.scale(w, -1), else: Quaternion.rotate(external_to_body, w)

      oracle = ref["sample"] || ref

      if msg.__struct__ == Apm and body_a do
        # The APM accessor double-inverts a body-A transform; compare its inverse action.
        assert_basis(Quaternion.inverse(external_to_body), oracle)
        assert_vector(Vector3.scale(body_spin, -1), List.to_tuple(oracle["omega_deg_s"]))
      else
        assert_basis(external_to_body, oracle)
        assert_vector(body_spin, List.to_tuple(oracle["omega_deg_s"]))
      end

      if msg.__struct__ == Aem do
        provider_q = if body_a, do: Quaternion.inverse(external_to_body), else: external_to_body
        assert_basis(provider_q, ref["provider"])
      end
    end
  end

  defp assert_basis(q, oracle) do
    for {axis, v} <- Enum.zip([{1, 0, 0}, {0, 1, 0}, {0, 0, 1}], oracle["basis"]),
        do: assert_vector(Quaternion.rotate(q, axis), List.to_tuple(v))
  end

  defp assert_vector(a, b, tol \\ 5.0e-15) do
    for i <- 0..2, do: assert_in_delta(elem(a, i), elem(b, i), tol)
  end

  defp view(type, values, extra \\ %{}) do
    meta =
      Map.merge(
        %{"REF_FRAME_A" => "EME2000", "REF_FRAME_B" => "SC_BODY_1", "ATTITUDE_TYPE" => type},
        extra
      )

    {:ok, %{samples: [{_, q, r}]}} =
      Aem.attitude(%Segment{metadata: meta, samples: [List.to_tuple(["epoch" | values])]})

    {q, r}
  end
end
