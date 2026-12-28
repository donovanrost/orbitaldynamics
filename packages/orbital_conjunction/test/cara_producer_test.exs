defmodule Orbital.Conjunction.CaraProducerTest do
  use ExUnit.Case, async: true
  alias Orbital.Ccsds.Cdm
  alias Orbital.Foundation.Matrix
  alias Orbital.Foundation.Vector3, as: V

  @dir Path.join(__DIR__, "fixtures/cara")
  @od ~w(RECOMMENDED_OD_SPAN ACTUAL_OD_SPAN OBS_AVAILABLE OBS_USED TRACKS_AVAILABLE TRACKS_USED RESIDUALS_ACCEPTED WEIGHTED_RMS)
  @physical ~w(AREA_PC CD_AREA_OVER_MASS CR_AREA_OVER_MASS SEDR)

  defp read(name), do: File.read!(Path.join(@dir, name))

  defp messages(file, folder) do
    hashes = JSON.decode!(read("sha256.json"))
    data = file |> read() |> :zlib.gunzip() |> JSON.decode!()

    for {id, b} <- data do
      assert Base.encode16(:crypto.hash(:sha256, b), case: :lower) ==
               hashes["DataFiles/#{folder}/#{id}.cdm"]
    end

    data
  end

  test "the original workbook bytes retain both signed terms and the exact baseline Pc" do
    data = messages("messages.json.gz", "PcTestCaseCDMs")
    assert map_size(data) == 53

    cases = JSON.decode!(read("cdms.json"))
    assert Enum.sort(Map.keys(data)) == Enum.sort(Enum.map(cases, & &1["id"]))

    for row <- cases do
      id = row["id"]
      b = Map.fetch!(data, id)
      assert {:ok, msg} = Cdm.decode(b, profile: :producer)
      assert {:ok, result} = Orbital.Conjunction.Cdm.assess(msg, radius_km: row["radius_km"])
      assert abs(result.probability / row["probability"] - 1) < 1.0e-6, id
      assert result.source_deviations == msg.deviations

      if String.starts_with?(id, "000030580_conj_000019175_") do
        assert {:error, %{reason: :invalid_value, line: 48}} = Cdm.decode(b)

        assert [
                 %{
                   kind: :negative_solved_for,
                   object: 1,
                   keyword: "CD_AREA_OVER_MASS",
                   line: 48,
                   supplied: "-0.048677"
                 },
                 %{
                   kind: :negative_solved_for,
                   object: 1,
                   keyword: "SEDR",
                   line: 50,
                   supplied: "-0.000001"
                 }
               ] = msg.deviations

        # These solved-for terms are not inputs to the encounter-plane calculation.
        strict =
          Enum.reduce(msg.deviations, String.split(b, "\n"), fn %{line: n, supplied: "-" <> v},
                                                                lines ->
            List.update_at(lines, n - 1, &String.replace(&1, "-" <> v, v, global: false))
          end)
          |> Enum.join("\n")

        assert {:ok, baseline} = Cdm.decode(strict)
        {first, second} = msg.objects

        positive =
          Map.new(first.additional, fn
            {key, value} when key in ["CD_AREA_OVER_MASS", "SEDR"] -> {key, -value}
            pair -> pair
          end)

        assert baseline === %{
                 msg
                 | objects: {%{first | additional: positive}, second},
                   deviations: []
               }

        assert {:ok, expected} =
                 Orbital.Conjunction.Cdm.assess(baseline, radius_km: row["radius_km"])

        assert result.probability === expected.probability
      else
        assert msg.deviations == []
        assert {:ok, ^msg} = Cdm.decode(b)
      end
    end
  end

  test "every sample has the expected strict result and ordered evidence" do
    samples = messages("samples.json.gz", "SampleCDMs")
    assert map_size(samples) == 34
    refs = JSON.decode!(read("offset_variation.json"))["cases"] |> Map.new(&{&1["id"], &1})

    entries =
      for {id, b} <- samples do
        assert {:ok, msg} = Cdm.decode(b, profile: :producer)
        expected = expected(id)
        assert Enum.map(msg.deviations, &{&1.kind, &1.keyword, &1.object, &1.line}) == expected

        case expected do
          [] ->
            assert {:ok, ^msg} = Cdm.decode(b)

          [{kind, key, _, line} | _] ->
            reason = if kind == :designator_grammar, do: :invalid_value, else: :invalid_unit
            assert {:error, %{reason: ^reason, keyword: ^key, line: ^line}} = Cdm.decode(b)
        end

        if String.starts_with?(id, ["Alfano", "Omitron"]) do
          [first, second] = refs[id]["objects"]
          {a, b} = msg.objects
          compare(a, first)
          compare(b, second)
        end

        if match?([{:velocity_unit_label, _, _, _} | _], expected), do: direction(msg)
        msg.deviations
      end

    assert Enum.frequencies_by(List.flatten(entries), & &1.kind) ==
             %{
               velocity_unit_label: 54,
               nan_placeholder: 432,
               designator_grammar: 41,
               truncated_unit: 28
             }
  end

  defp expected("OmitronTestCase_Test07_NonPDCovariance"), do: []
  defp expected("OmitronTestCase_Test08_3DNc"), do: [designator(1, 18), designator(2, 92)]

  defp expected("SingleCovTestCase1-" <> id) do
    extra = if id in ~w(3 11 12), do: [designator(2, 95)], else: []

    [{:truncated_unit, "RESIDUALS_ACCEPTED", 1, 40}] ++
      extra ++ [{:truncated_unit, "RESIDUALS_ACCEPTED", 2, 114}]
  end

  defp expected(_) do
    velocity =
      for {axis, line} <- Enum.with_index(~w(R T N), 11),
          do: {:velocity_unit_label, "RELATIVE_VELOCITY_" <> axis, nil, line}

    velocity ++
      Enum.flat_map([{1, 0}, {2, 74}], fn {i, offset} ->
        [
          designator(i, 19 + offset)
          | for(
              {k, line} <- Enum.with_index(@od, 32) ++ Enum.with_index(@physical, 43),
              do: {:nan_placeholder, k, i, line + offset}
            )
        ]
      end)
  end

  defp designator(i, line), do: {:designator_grammar, "INTERNATIONAL_DESIGNATOR", i, line}

  defp unit(v), do: V.scale(v, 1 / V.norm(v))

  defp axes({x, y, z, vx, vy, vz}) do
    r = {x, y, z}
    v = {vx, vy, vz}
    n = unit(V.cross(r, v))
    {r, v, [unit(r), V.cross(n, unit(r)), n]}
  end

  defp direction(%{objects: {a, b}} = msg) do
    {r, v, basis} = axes(a.state)
    {s, w, _} = axes(b.state)

    for {diff, reported, tol} <- [
          {V.subtract(r, s), Cdm.relative_position(msg), 0.002},
          {V.subtract(v, w), Cdm.relative_velocity(msg), 2.0e-6}
        ],
        {axis, x} <- Enum.zip(basis, Tuple.to_list(reported)) do
      assert_in_delta 1000 * V.dot(axis, diff), x, tol
    end

    assert_in_delta V.norm(Cdm.relative_velocity(msg)), msg.relative["RELATIVE_SPEED"], 1.0e-6

    for obj <- [a, b] do
      assert Map.take(obj.od, @od) == %{}
      assert Map.take(obj.additional, @physical) == %{}
      assert obj.metadata["INTERNATIONAL_DESIGNATOR"] == "UNKNOWN"
    end
  end

  # Compare all six inertial coordinates and the full Cartesian covariance
  # against the independent Python extraction, including position/velocity terms.
  defp compare(obj, ref) do
    assert Tuple.to_list(obj.state) == ref["state"]
    {_, _, basis} = axes(obj.state)
    q = Matrix.transpose(Enum.map(basis, &Tuple.to_list/1))
    zero = [0, 0, 0]
    rotation = Enum.map(q, &(&1 ++ zero)) ++ Enum.map(q, &(zero ++ &1))

    rtn =
      for i <- 0..5 do
        for j <- 0..5 do
          row = max(i, j)
          elem(obj.covariance.values, div(row * (row + 1), 2) + min(i, j)) / 1.0e6
        end
      end

    actual = Matrix.sandwich(rotation, rtn)

    for {x, y} <- Enum.zip(List.flatten(actual), List.flatten(ref["covariance"])) do
      assert_in_delta x, y, 1.0e-12 * max(1, abs(y))
    end
  end
end
