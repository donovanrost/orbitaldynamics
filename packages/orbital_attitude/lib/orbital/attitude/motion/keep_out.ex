defmodule Orbital.Attitude.Motion.KeepOut do
  @moduledoc """
  Closed angular envelopes for Motion.transition/4. Directions and body axes are
  normalized. A moving reference receives {first_epoch_s, last_epoch_s} and
  encloses every direction and apparent angular radius in that interval with
  {:ok, direction, radius_min_deg, radius_max_deg, drift_deg}, or returns :unknown.
  A point query should return the actual direction and radius with zero drift.
  """
  alias Orbital.Foundation.Arguments
  @enforce_keys [:cones]
  defstruct [:cones, :instrument, inconclusive: :refuse]

  def new!(rules, opts \\ [])

  def new!(rules, opts) when is_list(rules) and rules != [] do
    opts = Keyword.validate!(opts, inconclusive: :refuse, instrument: nil)

    cones =
      Enum.map(rules, fn %{id: id, axis: axis, reference: r, low: lo, high: hi} = rule ->
        Arguments.id!(id)
        Arguments.number!(lo, "minimum angle", -180, 180)
        Arguments.number!(hi, "maximum angle", lo, 180)
        ref = if is_function(r, 1), do: r, else: Arguments.unit!(r, "reference")
        %{rule | axis: Arguments.unit!(axis, "body axis"), reference: ref}
      end)

    unless Enum.uniq_by(cones, & &1.id) == cones and opts[:inconclusive] in [:refuse, :defer] and
             (is_nil(opts[:instrument]) or is_function(opts[:instrument], 2)),
           do: raise(ArgumentError, "invalid keep-out configuration")

    %__MODULE__{cones: cones, inconclusive: opts[:inconclusive], instrument: opts[:instrument]}
  end

  def new!(_, _), do: raise(ArgumentError, "a non-empty list of angular rules is required")

  @doc false
  def measure(%{instrument: nil}, _, f), do: f.()
  def measure(set, name, f), do: set.instrument.(name, f)
end
