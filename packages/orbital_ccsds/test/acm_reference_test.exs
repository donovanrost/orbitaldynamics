defmodule Orbital.Ccsds.AcmReferenceTest do
  use ExUnit.Case, async: true
  alias Orbital.Ccsds.Acm
  alias Orbital.Foundation.Quaternion
  @root Path.join(__DIR__, "fixtures/adm/orekit")
  @oracle JSON.decode!(File.read!(Path.join(@root, "acm.json")))
  @rad :math.pi() / 180

  test "both writers agree with the independent parser and angular coordinates" do
    for fmt <- [:kvn, :xml] do
      {:ok, bytes} = Acm.encode(AcmExamples.message("exchange"), format: fmt)
      {:ok, ours} = Acm.decode(bytes)
      compare(ours)

      raw = File.read!(Path.join(@root, "acm.#{fmt}"))
      assert {:error, %{reason: :unexpected_keyword, keyword: "NUMBER_STATES"}} = Acm.decode(raw)
      # Restore Table 5-4 order and the SANA sensor wrapper only.
      repaired =
        raw
        |> String.replace(
          ~r/([^\n]*EULER_ROT_SEQ[^\n]*\n)([^\n]*NUMBER_STATES[^\n]*\n[^\n]*ATT_TYPE[^\n]*\n)/,
          "\\2\\1"
        )
        |> String.replace(~r/<(\/?)SENSOR>/, "<\\1sensorData>")

      assert {:ok, other} = Acm.decode(repaired)
      compare(other)
      assert other.user_defined == ours.user_defined
      assert other.physical == ours.physical
      assert other.determination.children == ours.determination.children
    end
  end

  defp compare(m) do
    assert length(m.attitudes) == 6

    {:ok, origin} = Acm.epoch(m, 0.0)
    blocks = m.attitudes ++ m.covariances
    assert length(blocks) == length(@oracle["offsets"])

    for {block, offsets} <- Enum.zip(blocks, @oracle["offsets"]) do
      elapsed =
        Enum.map(block.rows, fn row ->
          {:ok, t} = Acm.epoch(m, elem(row, 0))
          Orbital.Foundation.Epoch.diff(t, origin)
        end)

      close(elapsed, offsets, 1.0e-12)
    end

    for {oracle, i} <- Enum.with_index(@oracle["states"]) do
      assert {:ok, view} = Acm.attitudes(m, i)
      assert view.frame_a_class == if(i == 1, do: :spacecraft_body, else: :celestial)
      [{_, q, r} | _] = view.samples

      if i == 5 do
        assert {:gyro_bias, bias} = r
        close(Tuple.to_list(bias), Enum.map(Enum.drop(oracle, 4), &(&1 / @rad)), 1.0e-15)
      else
        for {axis, expected} <- Enum.zip([{1, 0, 0}, {0, 1, 0}, {0, 0, 1}], oracle["basis"]) do
          close(Tuple.to_list(Quaternion.rotate(Quaternion.inverse(q), axis)), expected, 5.0e-15)
        end

        w =
          case r do
            {:reported, frame, w} ->
              assert frame == view.frame_b
              w

            {:derived, frame, w} ->
              assert frame == view.frame_a
              Quaternion.rotate(Quaternion.inverse(q), w)

            :unavailable ->
              assert i == 4
              {0, 0, 0}
          end

        close(Tuple.to_list(w), oracle["omega_deg_s"], 1.0e-13)
      end
    end

    for {expected, i} <- Enum.with_index(@oracle["covariances"]) do
      {:ok, %{units: units, samples: [{_, diag}]}} = Acm.covariances(m, i)

      si =
        Enum.zip_with(Tuple.to_list(diag), units, fn x, u ->
          if u == "1", do: x, else: x * @rad * @rad
        end)

      close(si, expected, 1.0e-15)
    end

    p = m.physical.fields
    assert [p["WET_MASS"], p["DRY_MASS"]] == @oracle["masses"]
    assert Tuple.to_list(p["CP"]) == @oracle["cp"]
    [a, b, c] = Enum.map(m.maneuvers, & &1.fields)

    assert [
             a["MAN_BEGIN_TIME"],
             a["MAN_DURATION"],
             b["MAN_BEGIN_TIME"],
             b["MAN_END_TIME"],
             c["MAN_BEGIN_TIME"],
             c["MAN_DURATION"]
           ] == @oracle["times"]

    assert Tuple.to_list(a["TARGET_MOMENTUM"]) == @oracle["momentum"]
    assert Tuple.to_list(b["TARGET_ATTITUDE"]) == @oracle["target"]
    assert_in_delta c["TARGET_SPINRATE"] * @rad, @oracle["spin"], 1.0e-15
    ad = m.determination
    assert ad.fields["AD_METHOD"] == @oracle["method"]
    assert ad.fields["NUMBER_STATES"] == @oracle["dimension"]
    assert length(ad.children) == @oracle["sensor_count"]
    sensor = hd(ad.children)
    assert sensor["SENSOR_FREQUENCY"] == @oracle["frequency"]

    close(
      Enum.map(Tuple.to_list(sensor["SENSOR_NOISE_STDDEV"]), &(&1 * @rad)),
      @oracle["noise"],
      1.0e-15
    )
  end

  defp close(a, b, tol) do
    assert length(a) == length(b)
    for {x, y} <- Enum.zip(a, b), do: assert_in_delta(x, y, tol)
  end
end
