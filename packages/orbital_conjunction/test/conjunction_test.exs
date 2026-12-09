defmodule Orbital.ConjunctionTest do
  use ExUnit.Case, async: true

  alias Orbital.Astro.{
    EarthOrientation.Matrix,
    EarthOrientation.Parameters,
    FrameTransform,
    LocalOrbitalFrame
  }

  alias Orbital.Foundation.{CentralBody, Epoch, Frame, StateVector}
  alias Orbital.Conjunction
  alias Orbital.Conjunction.Disc

  @fixture Path.join(__DIR__, "fixtures")
  defp read(path), do: File.read!(Path.join(@fixture, path)) |> JSON.decode!()

  defp messages do
    File.read!(Path.join(@fixture, "cara/messages.json.gz")) |> :zlib.gunzip() |> JSON.decode!()
  end

  defp state(r, v), do: StateVector.new!(r, v, Epoch.new!(0, :tai), Frame.gcrf())
  defp obj(m), do: state(List.to_tuple(m["position"]), List.to_tuple(m["velocity"]))

  defp fixture(row, r) do
    p = row["primary"]
    s = row["secondary"]

    Conjunction.assess(
      obj(p),
      {:inertial, p["covariance"]},
      obj(s),
      {:inertial, s["covariance"]},
      r
    )
  end

  test "53 CARA Pc2D values from decoded CDMs, including very small positive probabilities" do
    bytes = messages()
    cases = read("cara/cdms.json")
    assert length(cases) == 53

    for row <- cases do
      {:ok, msg} = Orbital.Ccsds.Cdm.decode(Map.fetch!(bytes, row["id"]))
      {:ok, res} = Conjunction.Cdm.assess(msg, radius_km: row["radius_km"])
      assert abs(res.probability / row["probability"] - 1) < 1.0e-6, row["id"]
    end
  end

  test "Alfano cases include narrow covariances and an undefined encounter plane" do
    for row <- read("cara/alfano.json") do
      result = fixture(row, row["radius_km"])

      if row["id"] == 12 do
        assert result == {:error, :zero_relative_speed}
      else
        assert {:ok, res} = result
        assert abs(res.probability / row["probability"] - 1) < 1.0e-6
      end
    end
  end

  test "Omitron GC and TCA differences are bounded by independently integrated values" do
    [regular, sweep, npd] = read("cara/omitron.json")

    for {row, truth, limits} <-
          Enum.zip([
            [regular, sweep],
            read("golden.json")["omitron"],
            [[2.0e-8], [0, 3.0e-8, 1.1e-8, 1.2e-4, 2.8e-4, 1.1e-4, 1.9e-4]]
          ]),
        {r, ref, exact, limit} <- Enum.zip([row["radii_km"], row["probabilities"], truth, limits]) do
      {:ok, res} = fixture(row, r)
      assert_in_delta res.probability, exact, exact * 2.0e-8
      assert_in_delta res.probability, ref, ref * limit
    end

    assert {:ok, %{probability: zero, remediated?: true, npd: %{combined: true}}} =
             fixture(npd, hd(npd["radii_km"]))

    assert zero == 0
  end

  test "Coppola bounds with gamma 1e-16 match the CARA linear duration vectors" do
    for row <- read("cara/duration.json") do
      {:ok, %{coppola_bounds_s: {a, b}}} = fixture(row, hd(row["radii_km"]))
      [u, v] = row["bounds_s"]
      assert_in_delta a, u, abs(u) * 5.0e-8
      assert_in_delta b, v, abs(v) * 5.0e-8
    end
  end

  test "independent radial integrals cover deep tails, thin ellipses and saturation" do
    for row <- read("golden.json")["stress"] do
      [x, z, sx, sz, r] = row["args"]
      pc = Disc.probability(x, z, sx, sz, r)
      assert abs(pc / row["pc"] - 1) < 1.0e-8
    end
  end

  test "probabilities increase with radius and fit inside the aligned square" do
    for {x, z, sx, sz} <- [{0, 0, 1, 1}, {3, 4, 2, 1}, {5, 0.2, 4, 0.02}] do
      values =
        for r <- [0.01, 0.1, 0.5, 1, 2, 3, 15] do
          pc = Disc.probability(x, z, sx, sz, r)

          interval = fn m, s ->
            (:math.erf((m + r) / (s * :math.sqrt(2))) - :math.erf((m - r) / (s * :math.sqrt(2)))) /
              2
          end

          assert pc <= interval.(x, sx) * interval.(z, sz) + 1.0e-15
          pc
        end

      assert values == Enum.sort(values)
    end
  end

  @diag {{1, 0, 0}, {0, 2, 0}, {0, 0, 3}}
  @tagged {:inertial, @diag}
  test "frame rotation, object swap, equal physical epochs and RTN input preserve Pc" do
    p = state({7000, 1, 2}, {1, 7, 0})
    s = state({7000.1, 2, 2}, {-1, -7, 1})
    m = Matrix.rz(0.9)

    rotate = fn s ->
      %{
        s
        | position_km: Matrix.rotate(m, s.position_km),
          velocity_km_s: Matrix.rotate(m, s.velocity_km_s)
      }
    end

    rtn = fn s ->
      {:ok, %{matrix: a}} = LocalOrbitalFrame.prepare(s, :rtn, :inertial)
      {:rtn, symmetric(Matrix.multiply(a, Matrix.multiply(@diag, Matrix.transpose(a))))}
    end

    rotated =
      {:inertial, symmetric(Matrix.multiply(m, Matrix.multiply(@diag, Matrix.transpose(m))))}

    {:ok, ref} = Conjunction.assess(p, @tagged, s, @tagged, 0.1)

    for {a, ca, b, cb} <- [
          {s, @tagged, p, @tagged},
          {rotate.(p), rotated, rotate.(s), rotated},
          {p, rtn.(p), s, rtn.(s)},
          {p, @tagged, %{s | epoch: Epoch.convert!(s.epoch, :tt)}, @tagged}
        ] do
      assert {:ok, res} = Conjunction.assess(a, ca, b, cb, 0.1)
      assert_in_delta ref.probability, res.probability, 1.0e-14
    end
  end

  defp symmetric({{a, b, c}, {_, d, e}, {_, _, f}}), do: {{a, b, c}, {b, d, e}, {c, e, f}}

  test "invalid encounter inputs and strict projected policy" do
    p = state({1, 0, 0}, {1, 0, 0})
    s = state({1, 1, 0}, {-1, 0, 0})
    check = fn b, c, r -> Conjunction.assess(p, c, b, c, r) end
    assert {:error, :zero_relative_speed} = check.(p, @tagged, 1)
    assert {:error, :missing_covariance} = check.(s, nil, 1)
    for r <- [-1, :infinity], do: assert({:error, :invalid_radius} = check.(s, @tagged, r))
    assert {:error, :epoch_mismatch} = check.(%{s | epoch: Epoch.shift(s.epoch, 1)}, @tagged, 1)
    assert {:error, :frame_mismatch} = check.(%{s | frame: Frame.teme()}, @tagged, 1)

    assert {:error, :unsupported_center} =
             check.(%{s | frame: %{s.frame | center: :mars}}, @tagged, 1)

    assert {:error, :nonpositive_projected_covariance} =
             check.(s, {:inertial, {{1, 0, 0}, {0, -2, 0}, {0, 0, -3}}}, 1)

    singular = {:inertial, {{1, 0, 0}, {0, 2, 0}, {0, 0, 0}}}

    assert {:error, :projected_covariance_requires_remediation} =
             Conjunction.assess(p, singular, s, singular, 1, npd: :reject)
  end

  test "decoded terrestrial states require EOP and the full PV rotation" do
    [row | _] = read("cara/cdms.json")
    {:ok, msg} = Orbital.Ccsds.Cdm.decode(messages()[row["id"]])
    {:ok, epoch} = Orbital.Ccsds.Cdm.tca(msg)
    {:ok, eop} = Parameters.new(Map.new(Parameters.fields(), &{&1, 0.0}))

    earthly = fn obj ->
      {x, y, z, vx, vy, vz} = obj.state
      s = StateVector.new!({x, y, z}, {vx, vy, vz}, epoch, Frame.earth_inertial_j2000())
      {:ok, %{state: fixed}} = FrameTransform.transform(s, Frame.itrf(), CentralBody.earth(), eop)
      pv = List.to_tuple(Tuple.to_list(fixed.position_km) ++ Tuple.to_list(fixed.velocity_km_s))
      %{obj | state: pv, metadata: Map.put(obj.metadata, "REF_FRAME", "ITRF")}
    end

    {a, b} = msg.objects
    fixed = %{msg | objects: {earthly.(a), earthly.(b)}}
    assert {:error, :earth_orientation_required} = Conjunction.Cdm.assess(fixed, radius_km: 0.01)
    {:ok, ref} = Conjunction.Cdm.assess(msg, radius_km: 0.01)
    {:ok, res} = Conjunction.Cdm.assess(fixed, radius_km: 0.01, frame_provider: eop)
    assert_in_delta res.probability, ref.probability, 1.0e-12
    assert {:error, :missing_or_invalid_object_radius} = Conjunction.Cdm.assess(msg)
    with_hbr = fn o -> %{o | additional: Map.put(o.additional, "HBR", 5.0)} end

    assert {:ok, %{radius_source: :object_radii, probability: pc}} =
             Conjunction.Cdm.assess(%{msg | objects: {with_hbr.(a), with_hbr.(b)}})

    assert pc == ref.probability
  end
end
