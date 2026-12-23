defmodule Orbital.Conjunction.Screening.ReportSpec do
  @moduledoc "Contract for source-scoped triage of received conjunction data messages."
  use Orbital.Artifact.Spec,
    contract: "conjunction_screening_report.v4",
    family: "conjunction_screening_report",
    version: 4,
    nested_contracts: []

  alias Orbital.Conjunction.Pc3D
  alias Orbital.Conjunction.Screening.{Assessment, Events, Policy}
  alias Orbital.Artifact.{Dataset, Encoding}
  import Orbital.Artifact.PrimitiveValidation, only: [error: 2]

  @scope "Received CDMs only. Input-quality checks cover a subset of CARA Appendix P. Passing the evaluated checks does not certify actionability."
  def assessment_scope, do: @scope
  schema_contract_field()
  field(:assessment_scope, :string, required: true, const: @scope)
  field(:dataset, :map, required: true)
  field(:policy, :map, required: true)
  field(:selection, :map, required: true)
  field(:counts, :map, required: true)
  field(:report_sha256, :string, required: true)

  field :members, list_of(:object), required: true do
    field(:name, :string, required: true)
    field(:status, enum(~w(accepted rejected duplicate conflict)), required: true)

    field :deviations, list_of(:object) do
      field(
        :kind,
        enum(
          ~w(velocity_unit_label nan_placeholder designator_grammar truncated_unit negative_solved_for)
        ),
        required: true
      )

      field(:keyword, :string, required: true)
      field(:line, :integer, min: 1, required: true)
      field(:object, :integer, nullable: true, required: true)
      field(:supplied, :string, required: true)
      field(:supplied_unit, :string, nullable: true, required: true)
      field(:interpreted_unit, :string, nullable: true, required: true)

      field(
        :interpretation,
        enum(~w(unit_relabelled_direction_unverified absent unknown table_unit kept_signed)),
        required: true
      )
    end

    field(:duplicate_of, :string)
    field(:error, :map)
    field(:message_id, :string)
    field(:originator, :string)
  end

  field :events, list_of(:object), required: true do
    field(:event_id, :string, required: true)
    field(:originator, :string, required: true)

    field(:latest_quality, enum(~w(checks_passed review_required insufficient_evidence)),
      required: true
    )

    field(:identity_method, enum(~w(explicit fallback)), required: true)
    field(:flags, list_of(:string), required: true)
    field(:review_required, :boolean, required: true)
    field(:tier_floor, enum(~w(elevated low)), required: true, nullable: true)
    field(:tier, enum(~w(high elevated low indeterminate)), required: true)

    field :updates, list_of(:object), required: true do
      field(:member, :string, required: true)
      field(:message_id, :string, required: true)
      field(:originator, :string, required: true)
      field(:creation_date, :string, required: true)
      field(:creation_tai_s, :number, required: true)
      field(:tca_tai_s, :number, required: true)
      field(:time_to_tca_s, :number, required: true)
      field(:age_s, :number, required: true)
      field(:reported, :map, required: true)
      field(:objects, list_of(:map), required: true)
      field(:comments, :map, required: true)
      field(:comment_evidence, list_of(:map), required: true)
      field(:radius, :map, required: true)
      field(:recomputed, :map, required: true)
      field(:comparison, :map, required: true)

      field(:quality, enum(~w(checks_passed review_required insufficient_evidence)),
        required: true
      )

      field(:flags, list_of(:string), required: true)
      field(:selected_pc_lower_bound, :number, required: true, nullable: true)
      field(:selected_pc, :number, required: true, nullable: true)
      field(:tier_floor, enum(~w(elevated low)), required: true, nullable: true)
      field(:tier, enum(~w(high elevated low indeterminate)), required: true)
    end

    field(:update_count, :integer, required: true, min: 1)
    field(:first_member, :string, required: true)
    field(:latest_member, :string, required: true)
    field(:max_member, :string, required: true, nullable: true)
    field(:latest_pc, :number, required: true, nullable: true)
    field(:max_pc, :number, required: true, nullable: true)
    field(:tca_span_tai_s, list_of(:number), required: true)
    field(:tca_passed, :boolean, required: true)
    field(:change, :map, required: true, nullable: true)
  end

  def counts(members, events) do
    updates = Enum.flat_map(events, & &1["updates"])
    assumed? = fn u -> "covariance_assumed" in u["flags"] end

    diagnostics =
      Map.new(~w(max_probability offset_variation), fn key ->
        present = for u <- updates, is_map(u["recomputed"][key]), do: u["recomputed"][key]
        skipped = Enum.count(present, &(&1["status"] == "skipped"))
        {key, %{"skipped" => skipped, "evaluated" => length(present) - skipped}}
      end)

    extra = for u <- updates, d = u["recomputed"]["pc3d"], is_map(d), do: d

    diagnostics =
      if extra == [] do
        diagnostics
      else
        Map.put(diagnostics, "pc3d", %{
          "skipped" => Enum.count(extra, &(&1["status"] == "skipped")),
          "evaluated" => Enum.count(extra, &(&1["evaluations"] > 0)),
          "usage_failures" => Enum.count(extra, &(&1["usage"]["status"] != "converged")),
          "triggered" => Enum.count(extra, &(&1["trigger"] not in [[], ["requested"]]))
        })
      end

    %{
      "diagnostics" => diagnostics,
      "assumed_updates" => Enum.count(updates, assumed?),
      "assumed_events" => Enum.count(events, &Enum.any?(&1["updates"], assumed?)),
      "members" => Enum.frequencies_by(members, & &1["status"]),
      "events" => length(events),
      "quality" => Enum.frequencies_by(events, & &1["latest_quality"]),
      "tiers" => Enum.frequencies_by(events, & &1["tier"]),
      "review_required" => Enum.count(events, & &1["review_required"])
    }
  end

  @doc "Canonical JSON SHA-256, excluding the digest field. Hash each event before encoding the next."
  def digest(report) do
    fields = report |> Map.delete("report_sha256") |> Enum.sort_by(&elem(&1, 0))
    hash = :crypto.hash_update(:crypto.hash_init(:sha256), "{")

    {hash, _} =
      Enum.reduce(fields, {hash, ""}, fn {key, value}, {hash, separator} ->
        hash = :crypto.hash_update(hash, [separator, Encoding.canonical_json(key), ":"])
        {hash_field(hash, key, value), ","}
      end)

    hash |> :crypto.hash_update("}") |> :crypto.hash_final() |> Base.encode16(case: :lower)
  end

  defp hash_field(hash, key, rows) when key in ["events", "members"] do
    {hash, _} =
      Enum.reduce(rows, {:crypto.hash_update(hash, "["), ""}, fn row, {hash, separator} ->
        {:crypto.hash_update(hash, [separator, Encoding.canonical_json(row)]), ","}
      end)

    :crypto.hash_update(hash, "]")
  end

  defp hash_field(hash, _, value), do: :crypto.hash_update(hash, Encoding.canonical_json(value))

  def semantic_checks(r, path) do
    members = r["members"]
    events = r["events"]
    names = Enum.map(members, & &1["name"])
    accepted = for m <- members, m["status"] == "accepted", do: m["name"]
    referenced = for e <- events, u <- e["updates"], do: u["member"]

    issues =
      []
      |> equal(path, r, "counts", counts(members, events))
      |> equal(path, r, "report_sha256", digest(r))
      |> equal(
        path <> ".selection",
        r["selection"],
        "policy_sha256",
        Encoding.content_digest(r["policy"])
      )

    manifest = r["dataset"]["members"]

    ledger_ok =
      match?({:ok, _}, Dataset.from_map(r["dataset"])) and is_list(manifest) and
        names == Enum.map(manifest, & &1["name"]) and Enum.sort(accepted) == Enum.sort(referenced) and
        valid_ledger?(members, manifest, r["selection"]["cdm_profile"])

    issues =
      if ledger_ok,
        do: issues,
        else: [
          error(path <> ".members", "inconsistent with the input manifest or event history")
          | issues
        ]

    analysis = r["selection"]["analysis_tai_s"]

    updates = Enum.flat_map(events, & &1["updates"])

    assumptions =
      for u <- updates,
          {obj, index} <- Enum.with_index(u["objects"]),
          obj["covariance"]["source"] == "assumed",
          do: [u["member"], index, obj["covariance"]["evidence"]]

    issues =
      equal(
        issues,
        path <> ".selection",
        r["selection"],
        "assumed_covariance_sha256",
        Encoding.content_digest(Enum.sort(assumptions))
      )

    by_name = Map.new(members, &{&1["name"], &1})

    with true <- ledger_ok,
         {:ok, policy} <- Policy.parse(r["policy"]),
         true <- is_number(analysis),
         true <- Enum.all?(updates, &valid_update?(&1, policy.fields, by_name)) do
      expected = Events.group(updates, policy.fields["tca_tolerance_s"], analysis)
      # OTP's JSON decoder represents null as :null; both forms have the same wire meaning.
      if Enum.map(events, &summary_fields/1) == Enum.map(expected, &summary_fields/1),
        do: issues,
        else: [
          error(path <> ".events", "grouping, ordering or summaries disagree with the histories")
          | issues
        ]
    else
      _ ->
        [
          error(path <> ".selection", "invalid policy, analysis epoch or update assessment")
          | issues
        ]
    end
  end

  defp valid_update?(u, p, by_name) do
    miss = u["reported"]["MISS_DISTANCE"]
    radius = u["radius"]["m"]
    radius = if radius == :null, do: nil, else: radius

    with true <- is_number(miss) and length(u["objects"]) == 2,
         true <-
           Enum.all?(
             u["objects"],
             &match?([a, b] when is_binary(a) and is_binary(b), &1["identity"])
           ),
         true <- covariance_evidence?(u, p),
         true <- diagnostic_flags?(u["recomputed"], u["flags"]),
         %{"deviations" => entries} = member <- by_name[u["member"]],
         true <-
           member["originator"] == u["originator"] and member["message_id"] == u["message_id"],
         true <- "producer_deviation" in u["flags"] == (entries != []),
         true <- valid_sources?(u, entries),
         selection <-
           Policy.selection(
             p,
             u["reported"]["COLLISION_PROBABILITY"],
             u["recomputed"]["probability"],
             miss,
             radius
           ) do
      Enum.sort(Enum.filter(u["flags"], &(&1 in ~w(pc3d_review pc3d_tier_differs)))) ==
        Enum.sort(Assessment.pc3d_flags(u["recomputed"]["pc3d"], selection, p)) and
        Assessment.quality(u["objects"]) == u["quality"] and
        Encoding.stringify_keys(Map.take(u, Map.keys(selection))) == selection
    else
      _ -> false
    end
  end

  defp covariance_evidence?(u, p) do
    result = u["recomputed"]
    objects = u["objects"]
    assumed = Enum.count(objects, &(&1["covariance"]["source"] == "assumed"))
    bound = result["known_covariance_bound"]["probability"]
    threshold = p["pc_thresholds"]["elevated"]

    Enum.all?(objects, fn obj ->
      unavailable =
        Enum.any?(
          ~w(position_covariance_present nondefault_covariance),
          &(obj["checks"][&1]["status"] == "failed")
        )

      case obj["covariance"] do
        %{"source" => "assumed", "evidence" => e} ->
          unavailable and is_map(e) and is_binary(e["model_id"]) and is_binary(e["model_digest"])

        %{"source" => "supplied"} ->
          not unavailable and obj["checks"]["nonzero_covariance"]["status"] != "failed"

        %{"source" => "unavailable"} ->
          unavailable or obj["checks"]["nonzero_covariance"]["status"] == "failed"

        _ ->
          false
      end
    end) and "covariance_assumed" in u["flags"] == assumed > 0 and
      "assumed_covariance" in u["flags"] ==
        (assumed > 0 and not (is_number(bound) and bound < threshold)) and
      diagnostic_decisions?(result, assumed, p, u["radius"]["m"])
  end

  defp diagnostic_decisions?(%{"error" => _}, _, _, _), do: true

  defp diagnostic_decisions?(r, assumed, p, radius_m) do
    max_pc = r["max_probability"]
    var = r["offset_variation"]
    floor = get_in(p, ["diagnostics", "variation_pc_floor"]) || 0

    valid_max =
      case max_pc do
        %{"status" => "skipped", "reason" => "cannot_reach_elevated", "upper_bound" => u} ->
          assumed == 0 and get_in(p, ["diagnostics", "max_probability"]) == "decision_relevant" and
            is_number(u) and u >= 0 and u < p["pc_thresholds"]["elevated"] and
            u === upper_bound(r, radius_m)

        %{"status" => "skipped"} ->
          false

        m when is_map(m) ->
          Map.has_key?(m, "probability") or Map.has_key?(m, "reason")

        _ ->
          false
      end

    valid_var =
      cond do
        assumed > 0 ->
          var == %{"status" => "skipped", "reason" => "assumed_position_covariance"}

        r["probability"] < floor ->
          var == %{"status" => "skipped", "reason" => "below_pc_floor", "floor" => floor}

        true ->
          var["status"] in ["converged", "unavailable"]
      end

    valid_max and valid_var and valid_bound?(r, assumed) and
      valid_pc3d?(r["pc3d"], get_in(p, ["diagnostics", "pc3d"]), var, r["probability"])
  end

  defp valid_pc3d?(nil, mode, _, _), do: is_nil(mode)

  defp valid_pc3d?(
         %{
           "method" => "hall_3d_nc",
           "model" => "two_body_equinoctial_gaussian_at_tca",
           "trigger" => trigger,
           "evaluations" => n
         } = d,
         mode,
         v,
         nominal
       )
       when is_list(trigger) and n in 0..8192 and not is_nil(mode) do
    valid =
      case d do
        %{"status" => "skipped", "reason" => "not_triggered"} ->
          mode == "triggered" and n == 0 and trigger == [] and v["exceeds_boundary?"] != true and
            v["status"] != "unavailable"

        %{
          "status" => "converged",
          "nc" => x,
          "reason" => "below_numerical_range",
          "peaks" => 0,
          "edge?" => false,
          "review?" => false,
          "pop_failures" => 0
        }
        when x == 0 ->
          n > 0 and trigger != []

        %{
          "status" => "converged",
          "nc" => x,
          "peaks" => k,
          "edge?" => edge,
          "extended" => e,
          "offset" => o,
          "sharp_integrand?" => sharp,
          "review?" => review
        }
        when is_number(x) and x > 0 and is_integer(k) and is_boolean(edge) and is_boolean(sharp) and
               is_number(e) and is_number(o) ->
          n > 0 and trigger != [] and
            review == (edge or k != 1 or e > 0.5 or o > 0.75 or sharp or x > 1)

        %{"status" => status, "reason" => reason} when status in ["unavailable", "unconverged"] ->
          is_binary(reason) and not Map.has_key?(d, "nc")

        _ ->
          false
      end

    valid and d["variation_skipped?"] == (v["status"] == "skipped") and
      valid_trigger?(mode, d, v, nominal)
  end

  defp valid_pc3d?(_, _, _, _), do: false

  @usage_parameters Encoding.encode_value(Pc3D.usage_parameters())
  defp valid_trigger?(mode, %{"usage" => %{"level" => level} = u} = d, v, nominal)
       when level in 0..20 and is_number(nominal) do
    with true <- Map.take(u, Map.keys(@usage_parameters)) == @usage_parameters,
         %{} = usage <- decode_usage(u, nominal) do
      variation = %{
        status: if(v["status"] == "unavailable", do: :unavailable),
        exceeds_boundary?: v["exceeds_boundary?"]
      }

      expected = if mode == "always", do: [:requested], else: Pc3D.triggers(usage, variation, nil)
      d["trigger"] == Encoding.encode_value(expected)
    else
      _ -> false
    end
  end

  defp valid_trigger?(_, _, _, _), do: false

  defp decode_usage(
         %{
           "basis" => "curvilinear",
           "status" => "converged",
           "extended" => e,
           "offset" => o,
           "inaccurate" => i,
           "proxy" => p,
           "log_factor" => f,
           "below_proxy?" => below,
           "level" => level
         } = u,
         nominal
       )
       when level > 0 and is_number(f) and is_number(i) and is_number(p) and is_number(e) and
              is_number(o) do
    if map_size(u) == map_size(@usage_parameters) + 9 and
         Enum.all?([e, o, i, p], &(&1 >= 0 and &1 <= 1)) and
         abs(i - (1.0 - :math.exp(-abs(f)))) <= 1.0e-14 and
         below == Pc3D.below_proxy?(i, p, nominal) do
      Map.merge(Pc3D.usage_parameters(), %{
        status: :converged,
        extended: e,
        offset: o,
        inaccurate: i,
        below_proxy?: below
      })
    end
  end

  defp decode_usage(
         %{
           "basis" => "rectilinear",
           "status" => "unconverged",
           "reason" => reason,
           "extended" => e,
           "offset" => o
         } = u,
         _
       )
       when is_number(e) and is_number(o) and e >= 0 and e <= 1 and o >= 0 and o <= 1 and
              reason in ~w(pop_failed invalid_metric singular_fit nonpositive_curvature refinement_limit) do
    if map_size(u) == map_size(@usage_parameters) + 6,
      do: Map.merge(Pc3D.usage_parameters(), %{status: :unconverged, extended: e, offset: o})
  end

  defp decode_usage(
         %{"basis" => "rectilinear", "status" => "unavailable", "reason" => reason, "level" => 0} =
           u,
         _
       )
       when is_binary(reason) and byte_size(reason) > 0 do
    if map_size(u) == map_size(@usage_parameters) + 4, do: %{status: :unavailable}
  end

  defp decode_usage(_, _), do: nil

  defp upper_bound(%{"miss_km" => [x, z], "sigma_km" => [sx, sz]}, r) when is_number(r) do
    Orbital.Conjunction.MaxProbability.upper_bound(%{
      miss_km: {x, z},
      sigma_km: {sx, sz},
      radius_km: r / 1000
    })
  end

  defp upper_bound(_, _), do: nil

  defp valid_bound?(r, 0), do: not Map.has_key?(r, "known_covariance_bound")

  defp valid_bound?(r, 2),
    do:
      r["known_covariance_bound"] == %{
        "status" => "unavailable",
        "reason" => "no_supplied_covariance"
      }

  defp valid_bound?(r, 1) do
    case r["known_covariance_bound"] do
      %{"status" => "available", "probability" => u} ->
        is_number(u) and u >= r["probability"] and u <= 1

      %{"status" => "unavailable", "reason" => reason} ->
        is_binary(reason) and reason != "no_supplied_covariance"

      _ ->
        false
    end
  end

  defp diagnostic_flags?(%{"error" => reason}, _flags), do: is_binary(reason)

  defp diagnostic_flags?(%{"offset_variation" => variation, "max_probability" => maximum}, flags)
       when is_map(variation) and is_map(maximum) do
    valid_variation =
      case variation do
        %{"status" => "converged", "metric" => v, "boundary" => b, "exceeds_boundary?" => exceeds}
        when is_number(v) and is_number(b) ->
          exceeds == v > b

        %{"status" => status, "reason" => reason} when status in ["unavailable", "skipped"] ->
          is_binary(reason)

        _ ->
          false
      end

    valid_variation and
      "pc2d_variation_boundary_exceeded" in flags == (variation["exceeds_boundary?"] == true) and
      "probability_dilution" in flags == (maximum["diluted?"] == true) and
      "offset_variation_unavailable" in flags == (variation["status"] == "unavailable")
  end

  defp diagnostic_flags?(_, _), do: false

  defp summary_fields(event) do
    event
    |> Map.put("updates", Enum.map(event["updates"], & &1["member"]))
    |> Encoding.stringify_keys()
  end

  defp valid_sources?(u, entries) do
    objects = u["objects"]

    Enum.all?(entries, fn entry ->
      key = entry["keyword"]

      case entry["kind"] do
        "velocity_unit_label" ->
          u["reported"][key] == Orbital.Ccsds.Number.read(entry["supplied"], entry["line"], key)

        "designator_grammar" ->
          entry["supplied"] in ["NONE", "NaN"] or
            entry["supplied"] == List.last(Enum.at(objects, entry["object"] - 1)["identity"])

        _ ->
          true
      end
    end) and Assessment.valid_citations?(objects, entries)
  end

  defp valid_entries?([], _), do: true

  defp valid_entries?(entries, "producer") when is_list(entries) do
    Enum.all?(entries, &valid_entry?/1) and
      Enum.sort_by(entries, & &1["line"]) == entries and
      Enum.uniq_by(entries, &{&1["object"], &1["keyword"]}) == entries
  end

  defp valid_entries?(_, _), do: false

  defp valid_entry?(entry) do
    d = Encoding.encode_value(entry)

    with {:ok, block, _, evidence} <-
           Orbital.Ccsds.Cdm.Producer.verify(
             d["keyword"],
             d["supplied"],
             d["supplied_unit"],
             d["line"]
           ) do
      valid_object = if block == :relative, do: is_nil(d["object"]), else: d["object"] in [1, 2]
      valid_object and Map.delete(d, "object") == Encoding.encode_value(evidence)
    else
      _ -> false
    end
  end

  defp valid_ledger?(members, manifest, profile) do
    digests = Map.new(manifest, &{&1["name"], &1["sha256"]})
    {rejected, decoded} = Enum.split_with(members, &(&1["status"] == "rejected"))

    profile in ["strict", "producer"] and
      Enum.all?(rejected, &(is_map(&1["error"]) and not Map.has_key?(&1, "deviations"))) and
      Enum.all?(decoded, &valid_entries?(&1["deviations"], profile)) and
      decoded
      |> Enum.group_by(&{&1["originator"], &1["message_id"]})
      |> Enum.all?(fn {{origin, id}, [first | others] = group} ->
        is_binary(origin) and is_binary(id) and
          if Enum.any?(others, &(digests[&1["name"]] != digests[first["name"]])) do
            Enum.all?(group, &(&1["status"] == "conflict"))
          else
            first["status"] == "accepted" and
              Enum.all?(
                others,
                &(&1["status"] == "duplicate" and &1["duplicate_of"] == first["name"] and
                    &1["deviations"] == first["deviations"])
              )
          end
      end)
  end

  defp equal(issues, path, map, key, value) do
    if Map.fetch(map, key) == {:ok, value},
      do: issues,
      else: [error(path <> "." <> key, "must match the underlying evidence") | issues]
  end
end
