defmodule Orbital.MissionReference.ContactStudy do
  @moduledoc "Synthetic shared gateway day. The caller supplies a local Sun/Moon SPK covering the study."
  alias Orbital.MissionReference.TransceiverStudy

  def inputs!(spk, kind) when kind in [:geo, :mixed, :saturated] do
    {m, s} = TransceiverStudy.inputs!(4, 4)
    epoch = m["epoch_s"]
    angle = 15 * :math.pi() / 180
    r = 42164
    v = :math.sqrt(398_600.4418 / r)

    geo = %{
      "position_km" => [r * :math.cos(angle), r * :math.sin(angle), 0],
      "velocity_km_s" => [-v * :math.sin(angle), v * :math.cos(angle), 0]
    }

    source = %{
      "kind" => "numerical",
      "gravity" => "j2",
      "third_body" => %{"spk_base64" => Base.encode64(spk)}
    }

    assets =
      for a <- m["assets"] do
        if kind == :mixed and a["id"] == "demo-1",
          do: a,
          else: Map.merge(a, %{"initial_state" => geo, "propagator" => source})
      end

    tx = Enum.at(m["requests"], 1)
    target = %{tx["target"] | "id" => "gateway", "latitude_deg" => 40, "longitude_deg" => -61}

    requests =
      for q <- m["requests"] do
        leo = kind == :mixed and q["id"] == "request-1"

        %{
          tx
          | "id" => q["id"],
            "target" => target,
            "value" => if(leo, do: 10, else: 1),
            "starts_at_s" => if(kind == :geo, do: epoch, else: epoch + 300),
            "ends_at_s" => epoch + if(kind == :saturated, do: 932, else: 86400)
        }
        |> put_in(["parameters", "terminal_g_over_t_db_k"], 35)
      end

    m =
      m
      |> Map.drop(~w(constellation demand_distribution))
      |> Map.merge(%{"assets" => assets, "requests" => requests, "mission_id" => "gateway_day"})

    plan = TransceiverStudy.plan(m)

    demands =
      Map.new(Enum.zip(assets, requests), fn {a, q} ->
        id = q["id"]
        leo = kind == :mixed and a["id"] == "demo-1"

        period =
          if kind == :geo and id == "request-1",
            do: 43200,
            else: q["ends_at_s"] - q["starts_at_s"]

        length =
          cond do
            leo -> 60
            kind == :saturated -> 300
            kind == :geo -> 180
            true -> 1100
          end

        {id,
         %{
           plan["demands"][id]
           | "assets" => [a["id"]],
             "kind" => "volume_bit",
             "amount" => length * 250_000,
             "max_session_s" => length,
             "min_gap_s" => 120,
             "period_s" => period
         }}
      end)

    gateway = %{
      "antennas" => if(kind == :geo, do: 2, else: 1),
      "setup_s" => if(kind == :geo, do: 300, else: 10),
      "teardown_s" => 20
    }

    plan = %{plan | "demands" => demands, "terminals" => %{"gateway" => gateway}}

    s =
      s
      |> Map.put("contact_plan", plan)
      |> put_in(["opportunity_search", "max_check_step_s"], 30)
      |> put_in(["opportunity_search", "max_evaluations"], 100_000)
      |> put_in(["resources", "sample_steps_s"], [60])
      |> put_in(["path_constraints", "sample_steps_s"], [30])

    # Co-located vehicles use the same initial attitude and park command.
    s =
      Enum.reduce(assets, s, fn asset, study ->
        id = asset["id"]

        if asset["propagator"] do
          study
          |> put_in(["attitude", "assets", id], s["attitude"]["assets"]["demo-3"])
          |> put_in(["horizon", "terminals", id], s["horizon"]["terminals"]["demo-3"])
        else
          study
        end
      end)

    s =
      s
      |> put_in(["resources", "max_intervals_per_asset"], 10000)
      |> put_in(["path_constraints", "max_samples_per_segment"], 10000)

    s =
      Enum.reduce(
        ~w(resources attitude path_constraints),
        s,
        &put_in(&2, [&1, "max_evaluations"], 1_000_000)
      )

    {m, s}
  end
end
