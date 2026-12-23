defmodule Orbital.MissionAnalysis.Attitude.Plan do
  @moduledoc """
  Recover an asset profile from a full attitude report. Geometry sources for
  moving laws are bound by request id at evaluation, independently of the saved
  verification grid. The caller declares the expected frame and time scale.
  """
  alias Orbital.Attitude.{Law, Profile}
  alias Orbital.Foundation.{Frame, Arguments}

  @doc "Bind each law key to the asset sampler and prepared model session of a run."
  def sources(profile, asset, sessions, state_at) do
    for %{kind: :law, key: id, law: law} <- profile.segments, is_nil(law.fixed), into: %{} do
      session = Map.fetch!(sessions, {asset.id, id})

      {id,
       fn epochs ->
         Enum.reduce_while(epochs, {:ok, []}, fn t, {:ok, rows} ->
           case state_at.(asset, t) do
             {:ok, state} -> {:cont, {:ok, [Map.put(session, :state, state) | rows]}}
             error -> {:halt, error}
           end
         end)
         |> case do
           {:ok, rows} -> {:ok, Enum.reverse(rows)}
           other -> other
         end
       end}
    end
  end

  def profile!(report, id, %Frame{} = frame, scale) do
    plan = report["attitude_planning"]

    if report["time_system"]["scale"] != Atom.to_string(scale),
      do: raise(ArgumentError, "plan time scale mismatch")

    terminal =
      if is_map(plan["horizon_coverage"]),
        do: get_in(plan, ["horizon_coverage", "assets", id, "terminal_motion"])

    transitions = Enum.filter(plan["transitions"], &(&1["asset_id"] == id))

    motions =
      for tr <- transitions ++ if(is_map(terminal), do: [terminal], else: []),
          tr["destination_epoch_s"] > tr["source_epoch_s"],
          do: Profile.motion(tr)

    activities =
      for a <- report["activities"], a["asset_id"] == id do
        f = a["attitude_frame"]

        unless f["name"] == Atom.to_string(frame.name) and
                 f["center"] == Atom.to_string(frame.center) and
                 f["orientation"] == Atom.to_string(frame.orientation),
               do: raise(ArgumentError, "plan attitude frame mismatch")

        spec = a["pointing_law"]
        unless spec["source"] == a["request_id"], do: raise(ArgumentError, "plan source mismatch")

        law =
          cond do
            is_list(spec["fixed"]) ->
              Law.inertial(spec["fixed"])

            spec["primary"] == "supplied" ->
              Law.supplied()

            true ->
              method =
                case spec["rate_method"] do
                  "fd" -> :fd
                  "analytic" -> :analytic
                end

              law =
                Law.track(direction(spec["primary"]), direction(spec["secondary"]),
                  mount: spec["body_to_payload_quaternion"]
                )

              %{law | method: method}
          end

        Profile.law(
          a["starts_at_s"],
          a["ends_at_s"],
          law,
          spec["source"],
          spec["derivative_step_s"]
        )
      end

    Profile.new!(frame, scale, Enum.sort_by(motions ++ activities, & &1.start))
  end

  defp direction(v) when is_list(v), do: {:inertial, Arguments.unit!(v, "inertial roll")}
  defp direction(%{"bisector" => [a, b]}), do: {:bisector, direction(a), direction(b)}
  defp direction(%{"body" => id}), do: {:body, id}
  defp direction(%{"spacecraft" => id}), do: {:spacecraft, id}

  for d <- [:site, :sun, :nadir, :velocity, :orbit_normal] do
    defp direction(unquote(Atom.to_string(d))), do: unquote(d)
  end

  defp direction(_), do: raise(ArgumentError, "unrecognized saved direction")
end
