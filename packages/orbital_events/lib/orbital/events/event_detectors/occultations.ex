defmodule Orbital.Events.EventDetectors.Occultations do
  @moduledoc "Finite spherical-source/occulter contact functions and uniform angular-disk lighting fraction."
  alias Orbital.Astro.Environment.Shadow
  alias Orbital.Events.EventSearch.{Function, Source}
  alias Orbital.Events.EventDetectors.Geometry
  alias Orbital.Foundation.Arguments

  def functions(
        id,
        %Source{} = luminary,
        luminary_radius_km,
        %Source{} = occulter,
        occulter_radius_km,
        opts
      ) do
    Arguments.id!(id)
    Arguments.positive!(luminary_radius_km, "luminary radius")
    Arguments.positive!(occulter_radius_km, "occulter radius")

    assumptions = %{
      "model" => "spherical_finite_source_occultation",
      "luminary" => Source.describe(luminary),
      "occulter" => Source.describe(occulter),
      "luminary_radius_km" => luminary_radius_km,
      "occulter_radius_km" => occulter_radius_km,
      "limits" => [
        "simultaneous geometric positions; no light-time, aberration, refraction, flattening or atmosphere",
        "requires nonoverlapping spheres with resolved near/far depth ordering",
        "visible fraction uses uniform angular-circle overlap; no limb darkening or radiance-weighted panel/beam integration"
      ]
    }

    Enum.map([:any, :umbra, :antumbra, :penumbra], fn kind ->
      Function.new!(
        id <> "." <> Atom.to_string(kind),
        fn observer ->
          with {:ok, g} <-
                 geometry(observer, luminary, luminary_radius_km, occulter, occulter_radius_km) do
            {value, rate} =
              case kind do
                :any -> {g.outer, g.outer_rate}
                :umbra -> {g.umbra, g.umbra_rate}
                :antumbra -> {g.antumbra, g.antumbra_rate}
                :penumbra -> {min(-g.outer, min(g.umbra, g.antumbra)), nil}
              end

            {:ok, value, rate, g.metadata}
          end
        end,
        [
          units: "1",
          condition: if(kind == :penumbra, do: :nonnegative, else: :nonpositive),
          assumptions: assumptions,
          labels: %{
            increasing:
              if(kind == :penumbra, do: "penumbra_entry", else: Atom.to_string(kind) <> "_exit"),
            decreasing:
              if(kind == :penumbra, do: "penumbra_exit", else: Atom.to_string(kind) <> "_entry")
          }
        ] ++ opts
      )
    end)
  end

  def geometry(observer, luminary, luminary_radius_km, occulter, occulter_radius_km) do
    Arguments.positive!(luminary_radius_km, "luminary radius")
    Arguments.positive!(occulter_radius_km, "occulter radius")

    with {:ok, s} <- Geometry.secondary(luminary, observer),
         {:ok, b} <- Geometry.secondary(occulter, observer) do
      geometry_states(observer, s, luminary_radius_km, b, occulter_radius_km)
    end
  end

  defdelegate geometry_states(observer, source, source_radius, occulter, occulter_radius),
    to: Shadow

  defdelegate visible_fraction(source_radius, occulter_radius, separation), to: Shadow
end
