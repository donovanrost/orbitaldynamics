defmodule Orbital.Conjunction.Screening.Assessment do
  @moduledoc false
  alias Orbital.Artifact.Encoding
  alias Orbital.Conjunction.{Cdm, Covariance}
  alias Orbital.Conjunction.Screening.{Comments, Policy}
  alias Orbital.Ccsds.Epoch

  def tai(text) do
    # elapsed/3 preserves UTC leap-second labels that a Foundation UTC epoch cannot represent.
    with {:ok, elapsed} <- Epoch.elapsed(text, "2000-01-01T12:00:00", "UTC"),
         do: {:ok, elapsed + Orbital.Foundation.LeapSeconds.tai_minus_utc(0)}
  end

  def build(name, msg, created, tca, analysis, p, eop, injected \\ %{}) do
    profile = p["profiles"][msg.header.originator]
    # In KVN the decoder attaches comments immediately before OBJECT1 to its metadata.
    {first, _} = msg.objects

    encounter_comments = %{
      relative: msg.relative_comments,
      object1_metadata: Map.get(first.comments, :metadata, [])
    }

    {rel, evidence, flags} = Comments.read(encounter_comments, profile, true)

    objects =
      for {obj, i} <- Enum.with_index(Tuple.to_list(msg.objects)),
          do: object(obj, profile, p, tca, injected[i], msg.deviations, i + 1)

    [{a, av, af}, {b, bv, bf}] = objects

    candidates =
      %{
        "caller_combined" => p["caller_combined_m"],
        "cara_relative_hbr" => rel["combined"],
        "ccsds_hbr_pair" => sum(a["physical"]["HBR"], b["physical"]["HBR"]),
        "operator_hbr_pair" => sum(positive(av["operator"]), positive(bv["operator"])),
        "exclusion_radius_pair" => sum(av["exclusion"], bv["exclusion"])
      }
      |> Map.reject(fn {_, v} -> is_nil(v) end)

    source = Enum.find(p["radius_sources"], &Map.has_key?(candidates, &1))
    radius = candidates[source]
    result = compute(msg, radius, eop, [a, b], p, injected)
    bound = result["known_covariance_bound"]["probability"]
    rep = msg.relative["COLLISION_PROBABILITY"]
    pc = result["probability"]
    comparison = compare(pc, rep, result["error"])

    discrepancy =
      comparison["status"] == "one_zero" or
        (is_number(comparison["log10_delta"]) and
           abs(comparison["log10_delta"]) > p["pc_disagreement_log10_tolerance"])

    selection = Policy.selection(p, rep, pc, msg.relative["MISS_DISTANCE"], radius)

    flags =
      flags ++
        af ++
        bf ++
        List.wrap(result["error"]) ++
        pc3d_flags(result["pc3d"], selection, p) ++
        for {f, true} <- [
              {"producer_deviation", msg.deviations != []},
              {"covariance_assumed", map_size(injected) > 0},
              {"assumed_covariance",
               map_size(injected) > 0 and
                 not (is_number(bound) and bound < p["pc_thresholds"]["elevated"])},
              {"pc_disagreement", discrepancy},
              {"probability_dilution", result["max_probability"]["diluted?"]},
              {"pc2d_variation_boundary_exceeded",
               result["offset_variation"]["exceeds_boundary?"]},
              {"offset_variation_unavailable",
               result["offset_variation"]["status"] == "unavailable"},
              {"radius_sources_disagree", disagree?(candidates)}
            ],
            do: f

    %{
      "member" => name,
      "message_id" => msg.header.message_id,
      "originator" => msg.header.originator,
      "creation_date" => msg.header.creation_date,
      "creation_tai_s" => created,
      "tca_tai_s" => tca,
      "time_to_tca_s" => tca - created,
      "age_s" => analysis - created,
      "reported" => Encoding.encode_value(msg.relative),
      "objects" => [a, b],
      "comments" => %{
        "header" => msg.header.comments,
        "relative" => msg.relative_comments,
        "user" => msg.user_comments
      },
      "comment_evidence" => evidence,
      "radius" => %{"source" => source, "m" => radius, "candidates_m" => candidates},
      "recomputed" => result,
      "comparison" => comparison,
      "quality" => quality([a, b]),
      "flags" => Enum.sort(Enum.uniq(flags))
    }
    |> Map.merge(selection)
  end

  @quality_checks ~w(position_covariance_present nonzero_covariance nondefault_covariance propagation_within_fit accepted_residuals weighted_rms)
  def quality(objects) do
    statuses =
      for obj <- objects, check <- @quality_checks, do: get_in(obj, ["checks", check, "status"])

    cond do
      "failed" in statuses -> "review_required"
      Enum.all?(statuses, &(&1 == "passed")) -> "checks_passed"
      true -> "insufficient_evidence"
    end
  end

  def review?(update) do
    update["quality"] == "review_required" or update["tier"] == "indeterminate" or
      is_binary(update["recomputed"]["error"]) or
      Enum.any?(
        update["flags"],
        &(&1 in ~w(pc3d_review pc3d_tier_differs assumed_covariance pc2d_variation_boundary_exceeded pc_disagreement malformed_comment conflicting_comment))
      )
  end

  def pc3d_flags(nil, _, _), do: []
  def pc3d_flags(%{"status" => "skipped"}, _, _), do: []

  def pc3d_flags(%{"status" => "converged", "nc" => nc, "review?" => review}, selection, p)
      when is_number(nc) do
    tier =
      cond do
        nc >= p["pc_thresholds"]["high"] -> "high"
        nc >= p["pc_thresholds"]["elevated"] -> "elevated"
        true -> "low"
      end

    for {flag, true} <- [
          {"pc3d_review", review},
          {"pc3d_tier_differs", tier != selection["tier"]}
        ],
        do: flag
  end

  def pc3d_flags(_, _, _), do: ["pc3d_review"]

  defp disagree?(candidates) do
    values = Map.values(candidates)
    values != [] and Enum.min(values) != Enum.max(values)
  end

  defp positive(v) when is_number(v) and v > 0, do: v
  defp positive(_), do: nil
  defp sum(a, b) when is_number(a) and is_number(b), do: a + b
  defp sum(_, _), do: nil

  defp object(o, profile, p, tca, injected, deviations, index) do
    {v, ev, flags} = Comments.read(o.comments, profile, false)
    cov = o.covariance && o.covariance.values
    block = if cov, do: for(i <- 0..5, do: elem(cov, i))
    scoped = profile in ~w(cara sds_annex_c)
    last = o.od["TIME_LASTOB_END"]
    interval = with true <- scoped and is_binary(last), {:ok, s} <- tai(last), do: tca - s
    span = o.od["ACTUAL_OD_SPAN"]
    residuals = o.od["RESIDUALS_ACCEPTED"]
    rms = o.od["WEIGHTED_RMS"]
    limit = get_in(p, ["rms_max", o.metadata["OBJECT_TYPE"]])

    checks = %{
      "position_covariance_present" => check(not is_nil(block), %{}),
      "nonzero_covariance" =>
        check(if(block, do: Enum.any?(block, &(&1 != 0))), %{"rtn_position_m2" => block}),
      "positive_definite" => check(positive_definite(block), %{}),
      "nondefault_covariance" =>
        check(if(scoped and block != nil, do: not default?(block)), %{"profile" => profile}),
      "propagation_within_fit" =>
        check(if(is_number(interval) and is_number(span), do: interval <= span * 86400), %{
          "last_observation" => last,
          "fit_days" => span,
          "propagation_s" => if(is_number(interval), do: interval)
        }),
      "accepted_residuals" =>
        check(
          if(is_number(residuals) and is_number(p["residuals_min_pct"]),
            do: residuals >= p["residuals_min_pct"]
          ),
          %{"percent" => residuals, "minimum" => p["residuals_min_pct"]}
        ),
      "weighted_rms" =>
        check(if(is_number(rms) and is_number(limit), do: rms <= limit), %{
          "value" => rms,
          "maximum" => limit
        })
    }

    row = %{
      "identity" => [o.metadata["CATALOG_NAME"], o.metadata["OBJECT_DESIGNATOR"]],
      "object_type" => o.metadata["OBJECT_TYPE"],
      "ref_frame" => o.metadata["REF_FRAME"],
      "physical" => Map.take(o.additional, ~w(HBR COV_CONFIDENCE COV_CONFIDENCE_METHOD)),
      "covariance" =>
        cond do
          injected ->
            %{"source" => "assumed", "evidence" => Encoding.encode_value(injected)}

          is_nil(block) or checks["nonzero_covariance"]["status"] == "failed" or
              checks["nondefault_covariance"]["status"] == "failed" ->
            %{"source" => "unavailable"}

          true ->
            %{"source" => "supplied"}
        end,
      "covariance_metadata" => Encoding.encode_value(o.covariance_metadata),
      "comments" => Encoding.encode_value(o.comments),
      "comment_evidence" => ev,
      "checks" => cite_sources(checks, deviations, index)
    }

    scale = o.covariance_metadata["CSCALE_FACTOR"]

    {row, v,
     if(is_number(scale) and scale != 1,
       do: ["covariance_scale_factor_not_unity" | flags],
       else: flags
     )}
  end

  @check_fields %{
    "ACTUAL_OD_SPAN" => "propagation_within_fit",
    "RESIDUALS_ACCEPTED" => "accepted_residuals",
    "WEIGHTED_RMS" => "weighted_rms"
  }

  def valid_citations?(objects, entries) do
    Enum.all?(Enum.with_index(objects, 1), fn {obj, index} ->
      Enum.all?(@check_fields, fn {key, check} ->
        entry = Enum.find(entries, &(&1["object"] == index and &1["keyword"] == key))
        expected = if entry, do: Map.take(entry, ~w(line supplied interpretation))
        get_in(obj, ["checks", check, "inputs", "source_deviation"]) == expected
      end)
    end)
  end

  defp cite_sources(checks, [], _), do: checks

  defp cite_sources(checks, deviations, index) do
    for d <- deviations,
        d.object == index,
        check = @check_fields[d.keyword],
        check,
        reduce: checks do
      acc ->
        put_in(
          acc,
          [check, "inputs", "source_deviation"],
          Encoding.encode_value(Map.take(d, [:line, :supplied, :interpretation]))
        )
    end
  end

  defp positive_definite([a, b, c, d, e, f]),
    do: Covariance.positive?({{a, b, d}, {b, c, e}, {d, e, f}})

  defp positive_definite(nil), do: nil

  defp default?([a, _, b, _, _, c]) do
    marker = (10 * 6_378_137.0) ** 2
    Enum.all?([a, b, c], &(abs(&1 / marker - 1) <= 0.02))
  end

  defp check(value, inputs),
    do: %{
      "status" =>
        case value do
          true -> "passed"
          false -> "failed"
          nil -> "not_evaluated"
        end,
      "inputs" => inputs
    }

  defp compute(_, nil, _, _, _, _), do: %{"error" => "missing_radius"}

  defp compute(msg, r, eop, objects, p, injected) do
    invalid =
      Enum.any?(objects, fn obj ->
        obj["covariance"]["source"] != "assumed" and
          Enum.any?(
            ~w(position_covariance_present nonzero_covariance nondefault_covariance),
            &(obj["checks"][&1]["status"] == "failed")
          )
      end)

    if invalid do
      %{"error" => "covariance_not_credible"}
    else
      opts = if eop, do: [frame_provider: eop], else: []

      mode =
        case get_in(p, ["diagnostics", "pc3d"]) do
          "always" -> true
          "triggered" -> [mode: :triggered]
          nil -> nil
        end

      diagnostics = [
        pc3d: mode,
        max_probability: [tolerance: Map.get(p, "dilution_tolerance", 0.001)],
        offset_variation: [boundary: Map.get(p, "variation_boundary", 0.8)],
        variation_pc_floor: get_in(p, ["diagnostics", "variation_pc_floor"]) || 0,
        max_decision_threshold:
          if(
            map_size(injected) == 0 and
              get_in(p, ["diagnostics", "max_probability"]) == "decision_relevant",
            do: p["pc_thresholds"]["elevated"]
          )
      ]

      blocks = Map.new(injected, fn {i, e} -> {i, {:rtn, e.matrix_km2}} end)

      case Cdm.assess(msg, [radius_km: r / 1000] ++ diagnostics ++ opts, blocks) do
        {:ok, res} ->
          res
          |> Map.take([
            :probability,
            :sigma_km,
            :miss_km,
            :npd,
            :remediated?,
            :linear_tca_offset_s,
            :coppola_bounds_s,
            :offset_variation,
            :max_probability
          ])
          |> Map.merge(if res.pc3d, do: %{pc3d: res.pc3d}, else: %{})
          |> Map.merge(
            if res.known_covariance_bound,
              do: %{known_covariance_bound: res.known_covariance_bound},
              else: %{}
          )
          |> Encoding.encode_value()

        {:error, reason} ->
          %{"error" => if(is_atom(reason), do: Atom.to_string(reason), else: inspect(reason))}
      end
    end
  rescue
    ArithmeticError -> %{"error" => "numerical_range"}
  end

  defp compare(c, r, error) when not is_number(c) or not is_number(r),
    do: %{
      "status" => "unavailable",
      "computed_error" => error,
      "reported_error" =>
        cond do
          is_tuple(r) -> "percentiles"
          is_nil(r) -> "missing"
          true -> nil
        end
    }

  defp compare(c, r, _) when c == 0 and r == 0, do: %{"status" => "both_zero"}

  defp compare(c, r, _) when c == 0 or r == 0,
    do: %{"status" => "one_zero", "zero" => if(c == 0, do: "recomputed", else: "reported")}

  defp compare(c, r, _),
    do: %{"status" => "compared", "log10_delta" => :math.log10(c) - :math.log10(r)}
end
