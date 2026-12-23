defmodule Orbital.MissionAnalysis.Scheduling.ContactPlan do
  @moduledoc "Validate RF alternatives once and partition their service targets into fixed periods."
  alias Orbital.Foundation.{Arguments, Epoch}
  alias Orbital.MissionAnalysis.Support

  def validate!(nil, _, requests, _, _) do
    if Enum.any?(requests, &radio?/1),
      do: raise(ArgumentError, "RF requests require a contact_plan")
  end

  def validate!(plan, assets, requests, attitude, scheduling) do
    {radios, images} = Enum.split_with(requests, &radio?/1)
    joint = images != []

    unless not joint or
             (is_map(plan["captures"]) and
                Enum.all?(images, &(&1.model.id() == "mission_analysis.model.imaging"))),
           do:
             raise(
               ArgumentError,
               "contact_plan cannot mix RF with ordinary or coverage requests on one attitude timeline"
             )

    if scheduling,
      do:
        raise(
          ArgumentError,
          "contact_plan cannot share capacity with command_delivery or another scheduling policy"
        )

    unless attitude && attitude.horizon,
      do: raise(ArgumentError, "contact_plan requires an attitude horizon")

    Support.fields!(
      plan,
      ~w(assets terminals demands sample_step_s retry_step_s max_retries) ++
        if(joint, do: ["captures"], else: []),
      "contact_plan"
    )

    positive!(plan["sample_step_s"])
    positive!(plan["retry_step_s"])
    seconds!(plan["max_retries"])
    a = Epoch.to_seconds(attitude.horizon.start)
    b = Epoch.to_seconds(attitude.horizon.stop)
    ids = Enum.map(assets, & &1.id)
    stations = plan["terminals"]
    radios_by_asset = plan["assets"]

    unless is_map(radios_by_asset) and Enum.sort(Map.keys(radios_by_asset)) == Enum.sort(ids) and
             is_map(stations),
           do: raise(ArgumentError, "contact assets or terminals missing")

    for {_, r} <- radios_by_asset do
      Support.fields!(r, ~w(links handover_s), "contact asset")

      unless r["links"] == 1,
        do: raise(ArgumentError, "only one simultaneous link per asset is supported")

      seconds!(r["handover_s"])
    end

    for {id, t} <- stations do
      Arguments.id!(id)
      Support.fields!(t, ~w(antennas setup_s teardown_s), "contact terminal")
      positive!(t["antennas"])

      seconds!(t["setup_s"])
      seconds!(t["teardown_s"])
    end

    for {id, rs} <- Enum.group_by(radios, & &1.subject.id) do
      unless Map.has_key?(stations, id) and length(Enum.uniq_by(rs, & &1.subject)) == 1,
        do: raise(ArgumentError, "missing or inconsistent contact terminal #{id}")
    end

    by_id = Map.new(radios, &{&1.id, &1})
    ds = plan["demands"]

    unless is_map(ds) and map_size(ds) > 0 and
             Enum.all?(ds, fn {_, d} -> is_map(d) and is_list(d["members"]) end) and
             Enum.sort(Enum.flat_map(ds, fn {_, d} -> d["members"] || [] end)) ==
               Enum.sort(Map.keys(by_id)),
           do: raise(ArgumentError, "each RF request must belong to exactly one demand")

    for {id, d} <- ds do
      Arguments.id!(id)

      if joint and (d["direction"] != "transmit" or d["from_storage"] != true),
        do: raise(ArgumentError, "joint_playback_requires_storage_transmit")

      target_fields =
        if d["kind"] == "delivery" do
          unless joint and match?([_], d["assets"]) and d["starts_at_s"] == a and
                   d["ends_at_s"] == b,
                 do: raise(ArgumentError, "delivery_requires_one_asset_and_full_horizon")

          positive!(d["deliver_within_s"])
          ["deliver_within_s"]
        else
          positive!(d["period_s"])
          Arguments.positive!(d["amount"], "period target")
          ~w(period_s amount) ++ if(Map.has_key?(d, "max_gap_s"), do: ["max_gap_s"], else: [])
        end

      Support.fields!(
        d,
        ~w(members assets starts_at_s ends_at_s direction from_storage priority min_session_s max_session_s min_gap_s kind) ++
          target_fields,
        "contact demand"
      )

      for k <- ~w(min_session_s max_session_s), do: positive!(d[k])
      seconds!(d["min_gap_s"])
      if Map.has_key?(d, "max_gap_s"), do: seconds!(d["max_gap_s"])

      unless d["kind"] in ~w(link_s volume_bit delivery) and is_list(d["assets"]) and
               d["assets"] != [] and
               d["assets"] -- ids == [] and d["members"] != [] and
               d["min_session_s"] <= d["max_session_s"] and
               d["min_session_s"] <= (d["period_s"] || b - a) and
               is_number(d["starts_at_s"]) and is_number(d["ends_at_s"]) and
               trunc(d["starts_at_s"]) == d["starts_at_s"] and
               trunc(d["ends_at_s"]) == d["ends_at_s"] and d["starts_at_s"] >= a and
               d["ends_at_s"] <= b and is_boolean(d["from_storage"]),
             do:
               raise(
                 ArgumentError,
                 "invalid bounds, assets or session limits for contact demand #{id}"
               )

      if d["from_storage"] do
        for asset <- d["assets"] do
          models =
            if attitude.resources, do: Map.get(attitude.resources.assets, asset, []), else: []

          path = attitude.path_constraints && attitude.path_constraints.assets[asset]

          unless Enum.any?(models, &(&1.module == Orbital.MissionAnalysis.Resource.DataStorage)) and
                   is_map(path) and
                   Enum.all?(d["members"], &Map.has_key?(path.activity_modes, &1)),
                 do:
                   raise(
                     ArgumentError,
                     "storage-backed contact requires recorder and activity mode for #{asset}"
                   )
        end
      end

      for member <- d["members"] do
        r = by_id[member]

        unless r.starts_at_s == d["starts_at_s"] and r.ends_at_s == d["ends_at_s"] and
                 r.duration_s == d["min_session_s"] and r.value == d["priority"] and
                 r.parameters["direction"] == d["direction"] and
                 Map.get(r.parameters, "from_storage", false) == d["from_storage"],
               do: raise(ArgumentError, "inconsistent RF member #{member} in demand #{id}")
      end
    end

    if Enum.sum_by(ds, fn {_, d} ->
         ceil((d["ends_at_s"] - d["starts_at_s"]) / (d["period_s"] || b - a))
       end) >
         100_000,
       do: raise(ArgumentError, "contact period limit exceeded")

    policy = %{plan: plan, start: ceil(a), stop: floor(b)}

    if joint,
      do: Map.put(policy, :inventory, inventory!(plan, assets, images, attitude)),
      else: policy
  end

  defp inventory!(plan, assets, images, attitude) do
    c = plan["captures"]
    Support.fields!(c, ~w(priorities site_change_s capture_guard_s), "captures")
    seconds!(c["site_change_s"])
    seconds!(c["capture_guard_s"])

    unless is_map(c["priorities"]) and
             Enum.sort(Map.keys(c["priorities"])) == Enum.sort(Enum.map(images, & &1.id)) and
             length(Enum.uniq_by(images, & &1.subject.id)) == length(images),
           do: raise(ArgumentError, "joint_capture_identity")

    Enum.each(Map.values(c["priorities"]), &seconds!/1)

    Map.new(assets, fn asset ->
      id = asset.id
      ds = for {key, d} <- plan["demands"], id in d["assets"], do: {key, d}

      if ds == [] or (length(ds) > 1 and Enum.any?(ds, fn {_, d} -> d["kind"] == "delivery" end)),
        do: raise(ArgumentError, "joint_delivery_ownership")

      recorders =
        Enum.filter(
          attitude.resources.assets[id],
          &(&1.module == Orbital.MissionAnalysis.Resource.DataStorage)
        )

      unless length(recorders) == 1, do: raise(ArgumentError, "joint_one_recorder_required")
      config = hd(recorders).configuration

      unless Map.get(config, "downlink_contacts", []) == [],
        do: raise(ArgumentError, "joint_external_contacts")

      path = attitude.path_constraints.assets[id]

      unless Enum.all?(Map.get(config, "phase_data_rate_bit_s", %{}), fn {_, v} -> v == 0 end) and
               Enum.all?(path.modes, fn {_, m} ->
                 Map.get(m, "data_rate_bit_s", 0) == 0 and
                   Map.get(m, "delivery_rate_bit_s", 0) == 0
               end),
             do: raise(ArgumentError, "joint_background_flow")

      unless Enum.all?(images, &Map.has_key?(path.activity_modes, &1.id)),
        do: raise(ArgumentError, "joint_capture_mode")

      camera = hd(images).model
      hardware = Map.fetch!(asset.capabilities, camera)
      frame = camera.payload!(hardware).volume
      unless trunc(frame) == frame, do: raise(ArgumentError, "joint_frame_bits")
      delay = Enum.find_value(ds, fn {_, d} -> d["deliver_within_s"] end)

      {id,
       %{
         initial: Map.get(config, "initial_bit", 0),
         frame: frame,
         delay: delay,
         demands: Enum.map(ds, &elem(&1, 0))
       }}
    end)
  end

  defp radio?(r),
    do:
      Code.ensure_loaded?(r.model) and function_exported?(r.model, :contact_rate, 1) and
        function_exported?(r.model, :contact_sample, 2)

  defp seconds!(x) when is_integer(x) and x >= 0, do: x
  defp seconds!(_), do: raise(ArgumentError, "expected nonnegative integer seconds")
  defp positive!(x) when is_integer(x) and x > 0, do: x
  defp positive!(_), do: raise(ArgumentError, "expected positive integer count or duration")

  def periods(%{"kind" => "delivery"} = d),
    do: [{trunc(d["starts_at_s"]), trunc(d["ends_at_s"]), :inventory}]

  def periods(d) do
    step = d["period_s"]

    for t <- trunc(d["starts_at_s"])..(trunc(d["ends_at_s"]) - 1)//step do
      u = min(t + step, trunc(d["ends_at_s"]))
      {t, u, d["amount"] * (u - t) / step}
    end
  end
end
