defmodule Orbital.Astro.Environment.AnalyticSun do
  @moduledoc """
  Low-precision geometric geocentric Sun, in km on EME2000 axes.
  Uses the solar longitude and range series of Montenbruck & Gill, Satellite
  Orbits, section 3.3.2. Mean-of-date equatorial components are precessed to
  J2000. Epochs are TDB seconds past J2000.
  """
  @behaviour Orbital.Astro.Environment.Provider
  alias Orbital.Astro.Environment.EphemerisTime
  alias Orbital.Foundation.Vector3
  alias Orbital.Astro.EarthOrientation.{Matrix, Model}
  @bias Model.bias()
  @identity "montenbruck_gill_sun_eme2000.v1"
  defstruct target: 10, observer: 399, axes: :eci_j2000, identity: @identity

  @impl true
  def id, do: "analytic_sun"

  @impl true
  def capabilities do
    %{
      "id" => "environment.provider.solar.analytic_sun",
      "schema_contract" => "environment_provider_capability.v1",
      "category" => "solar_direction",
      "model" => @identity,
      "source" => "Montenbruck and Gill, Satellite Orbits, section 3.3.2",
      "validation_level" => "analysis",
      "interpolation" => "analytic",
      "coverage" => %{
        "time_scale" => "tdb",
        "coverage_policy" => "analytic",
        "starts_at_s" => nil,
        "ends_at_s" => nil
      },
      "supported_bodies" => ["earth"],
      "supported_frames" => ["eci_j2000"],
      "supported_time_scales" => ["tdb", "tai", "utc"],
      "outputs" => ["position", "sun_direction"],
      "network_access" => false,
      "known_limits" => [
        "Geometric low-precision Sun without light time or aberration.",
        "At 128 DE440 epochs from January through December 2026, maximum errors were 0.00963 degrees and 12204 km. Accuracy outside this sample has not been evaluated.",
        "At 30 days the GEO test orbit differed by 8.45 m with DE440 Moon held fixed."
      ]
    }
  end

  @impl true
  def fetch(kind, opts) when kind in [:sun_direction, :position] do
    with true <- opts[:body] in [nil, :earth] and opts[:frame] in [nil, :eci_j2000],
         t when is_number(t) <- EphemerisTime.query_time(opts) do
      position = position(%__MODULE__{}, t)

      vector =
        if kind == :position,
          do: position,
          else: Vector3.scale(position, 1 / Vector3.norm(position))

      {:ok,
       %{
         "provider_id" => capabilities()["id"],
         "frame" => "eci_j2000",
         Atom.to_string(kind) => Tuple.to_list(vector)
       }}
    else
      false -> {:error, :ephemeris_frame_or_origin_mismatch}
      error -> error
    end
  end

  def fetch(kind, _), do: {:error, {:unsupported_environment_product, kind}}

  def position(%__MODULE__{}, t) when is_number(t) do
    centuries = t / 3_155_760_000
    m = 2 * :math.pi() * (0.9931267 + 99.9973583 * centuries)

    longitude =
      2 * :math.pi() *
        (0.7859444 + m / (2 * :math.pi()) +
           (6892 * :math.sin(m) + 72 * :math.sin(2 * m) + 6191.2 * centuries) / 1_296_000)

    range = 149_619_000 - 2_499_000 * :math.cos(m) - 21_000 * :math.cos(2 * m)
    y = range * :math.sin(longitude)
    eps = elem(Model.pfw06(centuries), 3)
    date_vector = {range * :math.cos(longitude), y * :math.cos(eps), y * :math.sin(eps)}
    icrf = Matrix.rotate(Matrix.transpose(Model.pmat06(centuries)), date_vector)
    Matrix.rotate(@bias, icrf)
  end
end
