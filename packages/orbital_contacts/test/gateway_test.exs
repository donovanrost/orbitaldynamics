defmodule Orbital.Contacts.GatewayTest do
  use ExUnit.Case, async: true
  alias Orbital.Contacts.Network, as: N
  alias Orbital.Link.Optical

  defp model do
    tx = %{power_w: 1, beam: {:gaussian, 1.0e-5}, efficiencies: %{}}

    rx = %{
      diameter_m: 0.1,
      obscuration: 0,
      efficiencies: %{},
      signal_efficiencies: %{},
      fov_rad: 0.001,
      filter_nm: 1,
      bodies: %{}
    }

    link = %{
      channel: [direction: :downlink],
      wavelength_m: 1.55e-6,
      bias_rad: 0,
      sigma_rad: 0,
      compensation: :none
    }

    mode = %{
      channel_bps: 1.0e9,
      net_fraction: 1,
      quantum_efficiency: 1,
      ber: 1.0e-9,
      implementation_db: 0,
      coding_db: 0,
      detector: :homodyne_bpsk
    }

    Optical.prepare(tx, rx, link, [mode], %{margin_db: 0, jitter: :mean})
  end

  test "piecewise clear probability, dedicated terminals and deferred assignment" do
    cols =
      Map.new(
        [
          time_s: [0, 20],
          range_km: [1000, 1000],
          paa_rad: [0, 0],
          elevation_rad: [1, 1],
          light_ab_s: [0.003, 0.004]
        ],
        fn {key, xs} -> {key, for(x <- xs, into: <<>>, do: <<x::float-native>>)} end
      )

    gather = fn spans when spans == [{0.0, 20.0}] -> %{count: 2, columns: cols} end
    source = %{intervals: <<0::float-native, 20::float-native>>, gather: gather}
    schedule = %{"g" => [{0, 5, 0.7}, {5, 10, 0.3}, {10, 15, 0}, {15, 20, 0.5}]}
    models = {model(), nil}
    [link] = N.gateways([{{"s", "g"}, source}], models, schedule) |> Enum.to_list()
    id = elem(link, 0)
    assert elem(link, 4) == {source.intervals, 7.0e8, 0.0}

    scan =
      Map.put(gather.([{0.0, 20.0}]), :windows, [
        %{start_s: 0, end_s: 20, usable_start_s: 0, status: :acquired}
      ])

    assert Enum.to_list(N.gateways([{{"s", "g"}, scan}], models, schedule)) == [N.resolve(link)]
    links = [link | for(k <- ~w(a b c), do: N.link(k, "s", k, :optical, [{0, 20, 2.0e9, 0.001}]))]
    caps = Map.new(~w(a b c g), &{&1, %{optical: 1}}) |> Map.put("s", %{optical: 2, dte: 1})
    opts = [classes: %{id => {:dte, :optical}}, acquisition_s: 1]
    lazy = N.assign(links, caps, opts)
    eager = N.assign(Enum.map(links, &N.resolve/1), caps, opts)
    assert Enum.to_list(N.timeline(lazy)) == Enum.to_list(N.timeline(eager))
    assert N.segments(lazy, id) == N.segments(eager, id)

    assert N.segments(lazy, id) == [
             {1.0, 5.0, 7.0e8, 0.004},
             {5.0, 10.0, 3.0e8, 0.004},
             {16.0, 20.0, 5.0e8, 0.004}
           ]

    assert N.chain(lazy, ["s", "g"], id, 0, 1000).status == :delivered
    assert N.chain(lazy, ["s", "g"], "unknown", 0, 1000).status == :missing_service
    assert N.chain(N.assign(links, caps), ["s", "g"], id, 0, 1000).status == :unassigned
    assert N.segments(lazy, id, :ba) == []
    assert N.segments(lazy, "c") == []
    assert N.segments(N.assign(links, caps), id) == []
  end
end
