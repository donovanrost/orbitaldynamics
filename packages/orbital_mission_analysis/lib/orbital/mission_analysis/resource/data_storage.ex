defmodule Orbital.MissionAnalysis.Resource.DataStorage do
  @moduledoc """
  Single fluid recorder with independently limited simultaneous write and playback.
  Rates are bits per second. Mode generation is measured after payload compression.
  Allocated half-open contact intervals declare information rate after channel coding.
  Contact epochs are seconds since J2000 on the planning horizon’s time scale.
  Their sourced efficiency accounts for framing and protocol overhead. Contact and
  mode boundaries split the timeline, so the constant net flow needs one clamp.
  """
  @behaviour Orbital.MissionAnalysis.Resource.Model
  alias Orbital.Foundation.Arguments
  alias Orbital.MissionAnalysis.Path.{CheckResult, Result}

  @required ~w(capacity_bit max_write_bit_s max_read_bit_s)
  @optional ~w(initial_bit reserve_bit phase_data_rate_bit_s downlink_contacts)
  @phases Orbital.MissionAnalysis.Resource.Model.phases()
  @max_contacts 512

  def id, do: "data_storage"

  def fidelity_declaration do
    %{
      "schema_contract" => "model_fidelity_declaration.v1",
      "model" => %{"id" => id(), "variant" => "fluid_recorder_v1"},
      "component_kinds" => ["mass_memory"],
      "binding_parameters" =>
        Map.new(
          [
            {"usable_capacity_bit", "bit",
             "Usable capacity after formatting and spare allocation."},
            {"max_write_bit_s", "bit/s", "Continuous recorder input bandwidth."},
            {"max_read_bit_s", "bit/s", "Continuous recorder playback bandwidth."}
          ],
          fn {key, unit, description} ->
            {key,
             %{
               "unit" => unit,
               "required" => true,
               "property" => key,
               "description" => description
             }}
          end
        ),
      "not_represented" => [
        %{
          "id" => "data_management",
          "properties" => ~w(partitions priorities deletion allocation_granularity),
          "conditions" => [],
          "description" =>
            "The recorder tracks aggregate volume. The derived data budget attributes playback by FIFO and rejects incoming overflow."
        },
        %{
          "id" => "controller",
          "properties" => ~w(shared_bandwidth compression capacity_fade),
          "conditions" => [],
          "description" =>
            "Read and write limits are independent. Compression is upstream and usable capacity stays fixed."
        }
      ],
      "out_of_scope" => [
        %{
          "id" => "equipment_power",
          "description" => "The battery model accounts for electrical input power.",
          "properties" => ["equipment_input_power"],
          "conditions" => []
        },
        %{
          "id" => "mass",
          "description" => "Part mass is accounted for in the dry-mass budget.",
          "properties" => ["mass"],
          "conditions" => []
        }
      ]
    }
  end

  def prepare(_asset, _context, config) do
    Arguments.fields!(config, @required ++ Map.keys(Map.take(config, @optional)), "data storage")
    capacity = Arguments.positive!(config["capacity_bit"], "capacity_bit")
    phase = Map.get(config, "phase_data_rate_bit_s", %{})

    unless is_map(phase) and Map.keys(phase) -- @phases == [],
      do: raise(ArgumentError, "invalid storage phase rates")

    Enum.each(phase, fn {_, rate} -> rate!(rate) end)
    contacts = Map.get(config, "downlink_contacts", [])

    unless is_list(contacts) and length(contacts) <= @max_contacts,
      do: raise(ArgumentError, "expected at most #{@max_contacts} downlink intervals")

    sorted = contacts |> Enum.map(&contact!/1) |> Enum.sort_by(& &1.start)

    Enum.reduce(sorted, nil, fn interval, previous ->
      if previous && interval.start < previous.stop,
        do: raise(ArgumentError, "overlapping downlink intervals")

      interval
    end)

    session = %{
      capacity: capacity,
      initial: Arguments.number!(Map.get(config, "initial_bit", 0), "initial_bit", 0, capacity),
      reserve: Arguments.number!(Map.get(config, "reserve_bit", 0), "reserve_bit", 0, capacity),
      write: rate!(config["max_write_bit_s"]),
      read: rate!(config["max_read_bit_s"]),
      phase: phase,
      contacts: List.to_tuple(sorted),
      edges: Enum.flat_map(sorted, &[&1.start, &1.stop]) |> Enum.dedup()
    }

    {:ok, session, Map.put(config, "model", "fluid_recorder_v1")}
  end

  defp contact!(row) do
    Arguments.fields!(
      row,
      ~w(contact_id starts_at_s ends_at_s rate_bit_s efficiency source),
      "downlink interval"
    )

    id = Arguments.id!(row["contact_id"])
    start = Arguments.number!(row["starts_at_s"], "contact start", -1.0e12, 1.0e12)
    stop = Arguments.number!(row["ends_at_s"], "contact end", -1.0e12, 1.0e12)
    efficiency = Arguments.positive!(row["efficiency"], "contact efficiency")

    unless stop > start and efficiency <= 1 and is_binary(row["source"]) and
             String.trim(row["source"]) != "",
           do:
             raise(
               ArgumentError,
               "expected a positive downlink interval with sourced efficiency in (0,1]"
             )

    %{id: id, start: start, stop: stop, offer: rate!(row["rate_bit_s"]) * efficiency}
  end

  defp rate!(value), do: Arguments.number!(value, "data rate (bit/s)", 0, 1.0e15)

  def initial(s),
    do: %{
      "stored_bit" => s.initial,
      "generated_bit" => 0.0,
      "written_bit" => 0.0,
      "downlinked_bit" => 0.0,
      "lost_bit" => 0.0,
      "unused_downlink_bit" => 0.0
    }

  def boundaries(s), do: s.edges

  @doc """
  Prove a constant activity mode impossible before sampling candidate starts.

  Write limits apply after compression and include the activity phase rate.
  An initially full recorder stays full if neither allocated contacts nor
  required playback in any mode can drain it. Conversely, an empty recorder
  cannot deliver if no mode or phase generates data. Decline inventory proofs
  when any possible flow invalidates the bound, even outside the proposed slot.
  """
  def refusal(s, modes, name) do
    params = modes[name]

    with %{"data_rate_bit_s" => base} when is_number(base) <- params,
         tx when is_number(tx) <- Map.get(params, "downlink_rate_cap_bit_s", 0),
         required when is_number(required) <- Map.get(params, "delivery_rate_bit_s", 0) do
      rate = generation(s, "activity", base)

      cond do
        rate > s.write ->
          %{
            "rule_id" => "data_storage_write_rate",
            "generation_bit_s" => rate,
            "max_write_bit_s" => s.write
          }

        rate > 0 and s.initial == s.capacity and s.reserve == 0 and s.contacts == {} and
            Enum.all?(modes, fn {_, m} -> Map.get(m, "delivery_rate_bit_s", 0) == 0 end) ->
          %{
            "rule_id" => "data_storage_capacity",
            "generation_bit_s" => rate,
            "initial_bit" => s.initial,
            "capacity_bit" => s.capacity,
            "no_drain" => true
          }

        required > 0 and s.initial == 0 and Enum.all?(s.phase, fn {_, r} -> r == 0 end) and
            Enum.all?(modes, fn {_, m} -> m["data_rate_bit_s"] == 0 end) ->
          %{
            "rule_id" => "data_storage_delivery",
            "delivery_rate_bit_s" => required,
            "initial_bit" => s.initial,
            "no_generation" => true
          }

        true ->
          nil
      end
    else
      _ -> nil
    end
  end

  defp generation(session, phase, rate), do: rate!(rate) + Map.get(session.phase, phase, 0)

  @doc false
  def decode(
        state,
        mode,
        s,
        <<index::unsigned-native-64, stored::float-native, generated::float-native,
          written::float-native, down::float-native, lost::float-native, unused::float-native,
          delivered::float-native, preempted::float-native, offer::float-native,
          drain::float-native, g::float-native, w::float-native, d::float-native,
          overflow::float-native, rejected::float-native, u::float-native, actual::float-native,
          read_margin::float-native, available::float-native, reserve::float-native,
          margin::float-native, write_margin::float-native>>
      ) do
    p = mode["parameters"]
    tx = Map.get(p, "downlink_rate_cap_bit_s", 0) * 1.0
    required = Map.get(p, "delivery_rate_bit_s", 0) > 0
    contact = if index > 0, do: elem(s.contacts, index - 1)

    next = %{
      state
      | "stored_bit" => stored,
        "generated_bit" => generated,
        "written_bit" => written,
        "downlinked_bit" => down,
        "lost_bit" => lost,
        "unused_downlink_bit" => unused
    }

    next =
      if required,
        do:
          Map.merge(next, %{"delivered_bit" => delivered, "preempted_downlink_bit" => preempted}),
        else: next

    reservation = if required, do: {actual, read_margin, available}

    render(
      next,
      s,
      tx,
      contact,
      {offer, drain, g, w, d, overflow, rejected, u},
      {reserve, margin, write_margin},
      reservation
    )
  end

  def step(state, input, dt, session) do
    params = input.mode["parameters"]
    generation = params["data_rate_bit_s"]
    tx = Map.get(params, "downlink_rate_cap_bit_s", 0)

    required = Map.get(params, "delivery_rate_bit_s", 0)

    if generation in [nil, :null] or tx == :null or required == :null do
      {:ok, state,
       Result.build(
         [
           %CheckResult{
             id: "data_storage_inputs",
             status: :unknown,
             details: %{"reason" => "mode_data_rate_unknown"}
           }
         ],
         %{}
       )}
    else
      g = generation(session, input.phase, generation)
      contact = lookup(session.contacts, input.epoch_s, 0, tuple_size(session.contacts))
      balance(state, dt, session, g, rate!(tx), contact, rate!(required))
    end
  end

  defp lookup(_, _, low, high) when low >= high, do: nil

  defp lookup(intervals, t, low, high) do
    mid = div(low + high, 2)
    row = elem(intervals, mid)

    cond do
      t < row.start -> lookup(intervals, t, low, mid)
      t >= row.stop -> lookup(intervals, t, mid + 1, high)
      true -> row
    end
  end

  defp balance(state, dt, s, generation, tx, contact, required) do
    offer = if contact, do: contact.offer, else: 0.0
    stored = state["stored_bit"]

    # A required activity owns the single read port for this entire interval.
    {service, cap} = if required > 0, do: {required, required}, else: {offer, tx}

    {next, written, delivered, overflow, rejected, unused, margin, drain} =
      Orbital.DataStorage.Recorder.balance(
        stored,
        s.capacity,
        generation,
        s.write,
        service,
        cap,
        s.read,
        dt
      )

    {downlinked, unused, downlink_rate} =
      if required > 0, do: {0, offer * dt, 0}, else: {delivered, unused, drain}

    updated = %{
      state
      | "stored_bit" => next,
        "generated_bit" => state["generated_bit"] + generation * dt,
        "written_bit" => state["written_bit"] + written,
        "downlinked_bit" => state["downlinked_bit"] + downlinked,
        "lost_bit" => state["lost_bit"] + rejected + overflow,
        "unused_downlink_bit" => state["unused_downlink_bit"] + unused
    }

    reservation =
      if required > 0 do
        {delivered, s.read - required, stored + (min(generation, s.write) - required) * dt}
      end

    updated =
      if required > 0 do
        Map.merge(
          updated,
          %{"delivered_bit" => delivered, "preempted_downlink_bit" => unused},
          fn _, total, bits -> total + bits end
        )
      else
        updated
      end

    render(
      updated,
      s,
      tx,
      contact,
      {offer, downlink_rate, generation * dt, written, downlinked, overflow, rejected, unused},
      {s.capacity - s.reserve - max(stored, next), margin, s.write - generation},
      reservation
    )
  end

  defp render(
         updated,
         s,
         tx,
         contact,
         {offer, downlink_rate, generated, written, downlinked, overflow, rejected, unused},
         {reserve, margin, write_margin},
         reservation
       ) do
    checks = [
      check("data_storage_capacity", margin, "bit"),
      check("data_storage_write_rate", write_margin, "bit/s")
    ]

    checks =
      if s.reserve > 0,
        do: [
          check("data_storage_reserve", reserve, "bit")
          | checks
        ],
        else: checks

    metrics = %{
      "contact_id" => if(contact, do: contact.id, else: :null),
      "offered_rate_bit_s" => offer,
      "downlink_rate_bit_s" => if(reservation, do: 0, else: downlink_rate),
      "read_limit_bit_s" => s.read,
      "mode_tx_cap_bit_s" => tx,
      "generated_bit" => generated,
      "written_bit" => written,
      "downlinked_bit" => if(reservation, do: 0, else: downlinked),
      "overflow_bit" => overflow,
      "write_rate_excess_bit" => rejected,
      "unused_downlink_bit" => unused
    }

    if reservation do
      {delivered, read_margin, available} = reservation

      checks = [
        check("data_storage_read_rate", read_margin, "bit/s"),
        check("data_storage_delivery", available, "bit") | checks
      ]

      volumes = %{"delivered_bit" => delivered, "preempted_downlink_bit" => unused}
      {:ok, updated, Result.build(checks, Map.merge(metrics, volumes))}
    else
      {:ok, updated, Result.build(checks, metrics)}
    end
  end

  defp check(id, margin, unit),
    do: %CheckResult{
      id: id,
      margin: margin,
      margin_unit: unit,
      status: if(margin >= 0, do: :supported, else: :violated)
    }
end
