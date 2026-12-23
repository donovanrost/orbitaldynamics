defmodule Orbital.Astro.Environment.FixedEnvironment do
  @moduledoc """
  Sample provider with a fixed solar direction and constant z-axis body rotation over
  finite coverage, in an explicit inertial frame.

  All orientation and time parameters are explicit assumptions. The Sun is
  fixed in the supplied inertial frame, so this provider is useful for short
  reference studies and analytic tests, not seasonal coverage predictions.
  The rotation angle comes from `ConstantEarthRotationProvider.rotation_angle_rad/4`;
  this module only adds the frame, epoch and coverage binding.
  Use `Orbital.Astro.Environment.EphemerisProvider` for kernel-backed solar products.
  """
  @behaviour Orbital.Astro.Environment.Provider

  @impl true
  def id, do: "fixed_environment"
  alias Orbital.Foundation.{Epoch, Frame}
  alias Orbital.Foundation.Arguments
  alias Orbital.Astro.Environment.ConstantEarthRotationProvider

  @enforce_keys [
    :frame,
    :epoch,
    :sun_direction,
    :rotation_rate_rad_s,
    :rotation_angle_rad,
    :starts_at_s,
    :ends_at_s
  ]
  defstruct @enforce_keys

  def new!(%Frame{} = frame, %Epoch{} = epoch, opts) do
    start =
      Arguments.number!(Keyword.fetch!(opts, :starts_at_s), "environment start", -1.0e12, 1.0e12)

    stop = Arguments.number!(Keyword.fetch!(opts, :ends_at_s), "environment end", -1.0e12, 1.0e12)

    unless start <= Epoch.to_seconds(epoch) and Epoch.to_seconds(epoch) <= stop and
             stop > start,
           do: raise(ArgumentError, "environment reference epoch must be inside finite coverage")

    %__MODULE__{
      frame: frame,
      epoch: epoch,
      starts_at_s: start,
      ends_at_s: stop,
      sun_direction: Arguments.unit!(Keyword.fetch!(opts, :sun_direction), "sun_direction"),
      rotation_rate_rad_s:
        Arguments.number!(
          Keyword.fetch!(opts, :rotation_rate_rad_s),
          "rotation_rate_rad_s",
          -1,
          1
        ),
      rotation_angle_rad:
        Arguments.number!(
          Keyword.fetch!(opts, :rotation_angle_rad),
          "rotation_angle_rad",
          -1.0e12,
          1.0e12
        )
    }
  end

  @impl true
  def at(%Epoch{} = epoch, %__MODULE__{} = config) do
    cond do
      epoch.scale != config.epoch.scale ->
        {:error, :environment_time_scale_mismatch}

      Epoch.to_seconds(epoch) < config.starts_at_s or
          Epoch.to_seconds(epoch) > config.ends_at_s ->
        {:error, :environment_outside_coverage}

      true ->
        {:ok,
         %{
           frame: config.frame,
           epoch: epoch,
           sun_direction: config.sun_direction,
           sun_direction_rate: {0.0, 0.0, 0.0},
           sun_direction_acceleration: {0.0, 0.0, 0.0},
           fixed_spin: {0.0, 0.0, config.rotation_rate_rad_s},
           rotation_angle_rad:
             ConstantEarthRotationProvider.rotation_angle_rad(
               Epoch.to_seconds(epoch),
               config.rotation_rate_rad_s,
               Epoch.to_seconds(config.epoch),
               config.rotation_angle_rad
             )
         }}
    end
  end

  @impl true
  def sun_direction_rate_bound(config, {a, b})
      when a >= config.starts_at_s and b <= config.ends_at_s and a <= b, do: {:ok, 0.0}

  def sun_direction_rate_bound(_, _), do: :unknown

  @impl true
  def deterministic?(%__MODULE__{}), do: true
  def deterministic?(_), do: false

  @impl true
  def describe(config) do
    %{
      "model" => "fixed_sun_constant_body_rotation",
      "validation_level" => "assumption_declared",
      "frame" => Atom.to_string(config.frame.name),
      "time_scale" => Atom.to_string(config.epoch.scale),
      "reference_epoch_s" => Epoch.to_seconds(config.epoch),
      "sun_direction" => Tuple.to_list(config.sun_direction),
      "rotation_rate_rad_s" => config.rotation_rate_rad_s,
      "rotation_angle_at_reference_epoch_rad" => config.rotation_angle_rad,
      "coverage" => %{"starts_at_s" => config.starts_at_s, "ends_at_s" => config.ends_at_s},
      "known_limits" => [
        "fixed Sun direction is not an ephemeris",
        "constant z-axis rotation; no orientation corrections"
      ]
    }
  end
end
