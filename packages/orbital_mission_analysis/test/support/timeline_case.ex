defmodule Orbital.MissionAnalysis.TimelineCase do
  @moduledoc false
  alias Orbital.Foundation.{Epoch, Frame}
  alias Orbital.MissionAnalysis.{ReportData, Resource.DataStorage, Resource.Runner}

  def contact(a, b, id),
    do: %{
      "contact_id" => id,
      "starts_at_s" => a,
      "ends_at_s" => b,
      "rate_bit_s" => 16,
      "efficiency" => 0.5,
      "source" => "test allocation"
    }

  def config(c \\ 20, i \\ 8, w \\ 6, r \\ 4),
    do: %{
      "capacity_bit" => c,
      "initial_bit" => i,
      "max_write_bit_s" => w,
      "max_read_bit_s" => r,
      "downlink_contacts" => [contact(2.5, 5, "first"), contact(5, 20, "second")]
    }

  def mode(g, t, d),
    do: %{
      "name" => "test",
      "parameters" => %{
        "data_rate_bit_s" => g,
        "downlink_rate_cap_bit_s" => t,
        "delivery_rate_bit_s" => d
      }
    }

  def segment(a, b, g, t, d),
    do: %{
      start: a,
      stop: b,
      mode: mode(g, t, d),
      phase: "activity",
      scope: "activity:image",
      profile: %{kind: :hold, quaternion: {1, 0, 0, 0}}
    }

  def history(:hand),
    do: [
      segment(0, 2.5, 4, 4, 0),
      segment(2.5, 5, 2, 4, 0),
      segment(5, 9, 2, 4, 4),
      segment(9, 11, 0, 4, 4),
      segment(11, 20, 0, 4, 0),
      segment(20, 25, 4, 4, 0)
    ]

  def history(:seeded) do
    :rand.seed(:exsss, {312, 41, 909})

    for i <- 0..299,
        do:
          segment(i, i + 1, :rand.uniform() * 10, :rand.uniform(6), Enum.random([0, 0, 0, 3, 5]))
  end

  def history(:unknown), do: history(:hand) ++ [segment(25, 30, :null, 0, 0)]

  def inputs(segments, compact, step, config \\ config()) do
    {:ok, s, assumptions} = DataStorage.prepare(nil, nil, config)

    model = %{
      id: "memory",
      module: DataStorage,
      initial: DataStorage.initial(s),
      session: s,
      assumptions: assumptions,
      boundary_status: :complete
    }

    policy = %{
      resources: %{
        compact_replay: compact,
        sample_steps_s: [step],
        max_intervals_per_asset: 100_000
      },
      horizon: %{start: Epoch.new!(0, :tai), stop: Epoch.new!(List.last(segments).stop, :tai)}
    }

    state = %{frame: Frame.new!(:toy, :toy, :inertial)}

    [
      %{id: "a"},
      segments,
      s.edges,
      [model],
      policy,
      fn _, _ -> {:ok, state} end,
      %{resource: %{evaluations: 0, policy: %{max_evaluations: 100_001}}},
      false
    ]
  end

  def run(args) do
    {:ok, report, cache} = apply(Runner, :sampled, args)
    {ReportData.encode(report), cache.resource.evaluations}
  end

  def corpus do
    for kind <- [:hand, :unknown, :seeded], compact <- [true, false] do
      {report, n} = run(inputs(history(kind), compact, if(kind == :seeded, do: 1, else: 2.5)))

      %{
        "report" => report,
        "evaluations" => n,
        "digest" => Orbital.Artifact.Encoding.content_digest(report)
      }
    end
  end

  def freeze(%{"report" => %{"models" => [model]}} = sample) do
    Map.put(
      sample,
      "report",
      if(hd(model["levels"])["requested_interval_count"] > 100, do: :null, else: model)
    )
  end

  def measured(args), do: Orbital.MissionAnalysis.Budget.with_stage_times(fn -> run(args) end)

  def worker_sample(asset, t) do
    if :persistent_term.get({__MODULE__, :fail}, false),
      do: interrupt(asset, t),
      else: interrupt(asset, 0)
  end

  def interrupt(_, t) when t > 3, do: {:error, :interrupted}
  def interrupt(_, _), do: {:ok, %{frame: Frame.new!(:toy, :toy, :inertial)}}
end
