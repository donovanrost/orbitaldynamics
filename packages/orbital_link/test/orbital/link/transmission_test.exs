defmodule Orbital.Link.TransmissionTest do
  use ExUnit.Case, async: true
  alias Orbital.Link.Transmission

  defp mode(eta, es) do
    %{
      "id" => "test",
      "source" => "ETSI EN 302 307-1 V1.4.1, Tables 5a and 13",
      "net_bits_per_symbol" => eta,
      "roll_off" => 0.25,
      "symbol_rates_sps" => [1.0e6],
      "modulation_loss_db" => 0,
      "implementation_loss_db" => 0,
      "threshold" => %{
        "basis" => "es_n0",
        "value_db" => es,
        "target" => %{"metric" => "per", "probability" => 1.0e-7}
      }
    }
  end

  test "ETSI normal FECFRAME, no pilots, ideal AWGN performance at QEF" do
    # Table 5a BCH payload lengths; clause 6 Table 13 prints net efficiency to six decimals.
    for {m, k_bch, eta, es} <- [
          {2, 16008, 0.490243, -2.35},
          {2, 32208, 0.988858, 1.0},
          {3, 43040, 1.980636, 6.62},
          {4, 48408, 2.966728, 10.21},
          {5, 58192, 4.453027, 16.05}
        ] do
      assert Float.round((k_bch - 80) / (64800 / m + 90), 6) == eta
      {:ok, frontier} = Transmission.prepare(mode(eta, es), 1.25e6, 0)

      assert %{
               closure_c_n0_db_hz: closure,
               symbol_rate_sps: rs,
               information_rate_bps: rate,
               occupied_bandwidth_hz: 1.25e6
             } = Transmission.row(frontier, 0)

      assert closure == es + 60
      assert Transmission.evaluate(frontier, closure) == {0, 0.0}
      <<bits::64>> = <<closure::float>>
      <<below::float>> = <<bits - 1::64>>
      assert {:below_threshold, margin} = Transmission.evaluate(frontier, below)
      assert margin < 0
      assert rate == rs * eta
      assert_in_delta closure - 10 * :math.log10(rate), es - 10 * :math.log10(eta), 1.0e-12
    end
  end

  test "Gray QPSK bit threshold counts two demodulated bits per symbol before framing" do
    {eb, _} =
      Enum.reduce(1..60, {0.0, 20.0}, fn _, {lo, hi} ->
        mid = (lo + hi) / 2
        ber = 0.5 * :math.erfc(:math.sqrt(:math.pow(10, mid / 10)))
        if ber > 1.0e-5, do: {mid, hi}, else: {lo, mid}
      end)

    assert_in_delta eb, 9.58786, 0.00002

    m = %{
      mode(1.8, 0)
      | "threshold" => %{
          "basis" => "eb_n0",
          "value_db" => eb,
          "reference_bits_per_symbol" => 2,
          "target" => %{"metric" => "ber", "probability" => 1.0e-5}
        },
        "symbol_rates_sps" => [2.0e6, 1.0e6],
        "implementation_loss_db" => 1.5,
        "modulation_loss_db" => 0.5
    }

    {:ok, f} = Transmission.prepare(m, 3.0e6, 3)
    assert {0, margin} = Transmission.evaluate(f, 79)
    assert_in_delta margin, 79 - (eb + 10 * :math.log10(2.0e6) + 5), 1.0e-12
    %{information_rate_bps: rate} = Transmission.row(f, 0)
    assert_in_delta 79 - 10 * :math.log10(rate), 16.44727495, 1.0e-8
  end

  test "prepared selection agrees with exhaustive bandwidth and power checks" do
    :rand.seed(:exsss, {17, 29, 41})

    for _ <- 1..40 do
      rates = Enum.take_random(1..200, 16) ++ [201]
      {:ok, f} = Transmission.prepare(%{mode(1.25, 1) | "symbol_rates_sps" => rates}, 250, 2)

      selected =
        for cn0 <- 0..30 do
          expected =
            rates
            |> Enum.filter(&(&1 * 1.25 <= 250 and 3 + 10 * :math.log10(&1) <= cn0))
            |> Enum.max(fn -> 0 end)

          case Transmission.evaluate(f, cn0) do
            {:below_threshold, shortfall} ->
              assert shortfall < 0
              assert expected == 0

            {i, margin} ->
              assert margin >= 0
              assert expected == Transmission.row(f, i).symbol_rate_sps
          end

          expected
        end

      assert Enum.sort(selected) == selected
    end
  end

  test "invalid rate, threshold, loss and allocation declarations are diagnosed" do
    m = mode(1, 1)

    # A finite but ineligible setting must not overflow the bandwidth product and hide a usable clock.
    assert {:ok, f} = Transmission.prepare(%{m | "symbol_rates_sps" => [1, 1.7e308]}, 10, 0)
    assert Transmission.row(f, 0).symbol_rate_sps == 1

    for {field, value, reason} <- [
          {"symbol_rates_sps", [1, 1.0], :duplicate_symbol_rate},
          {"id", "bad id", :invalid_id},
          {"source", " ", :invalid_source},
          {"threshold", put_in(m["threshold"], ["target", "probability"], 1),
           :invalid_target_probability},
          {"symbol_rates_sps", [Integer.pow(10, 400)], :invalid_symbol_rate},
          {"symbol_rates_sps", [0], :invalid_symbol_rate},
          {"symbol_rates_sps", [1000], :no_rate_fits_allocation},
          {"net_bits_per_symbol", Integer.pow(10, 400), :invalid_net_bits_per_symbol},
          {"modulation_loss_db", -1, :invalid_modulation_loss_db},
          {"implementation_loss_db", -1, :invalid_implementation_loss_db},
          {"threshold", Map.put(m["threshold"], "basis", "eb_n0"),
           :missing_reference_bits_per_symbol}
        ] do
      assert {:error, ^reason} = Transmission.prepare(Map.put(m, field, value), 10, 0)
    end
  end
end
