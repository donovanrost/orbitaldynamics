defmodule Orbital.Attitude.EnvelopeTest do
  use ExUnit.Case, async: true
  alias Orbital.Attitude.{AgilityCases, EnvelopeCases, Motion}
  alias Motion.{Envelope, RigidBody}
  alias Orbital.Foundation.Vector3, as: V
  @q {1.0, 0.0, 0.0, 0.0}
  @bias {0, 0, 1.0e-5}

  defp digest(terms) do
    Base.encode16(:crypto.hash(:sha256, :erlang.term_to_binary(terms, [:deterministic])))
  end

  defp phases(law) do
    for d <- [{0, 0, 0}, @bias],
        l <- [{0, 0, 0.04}, {0.04, 0, 0}, {0.02, 0.03, -0.01}],
        sign <- [-1, 1],
        kind <- [:slew, :brake, :ramp] do
      m = Map.merge(EnvelopeCases.model(law, d), %{l: l, radius: V.norm(d) * 150})
      n = if kind == :slew, do: 125.0, else: 0.7
      Envelope.phase(m, @q, {0, 0, sign * n}, n, 8, 3, kind)
    end
  end

  defp plans(law) do
    m = EnvelopeCases.model(law, @bias)
    {p, q, l} = AgilityCases.scenario(m, 150)

    rigid =
      RigidBody.new!(%{
        inertia_tensor_kg_m2: Motion.Inertia.list(m.hardware.inertia),
        max_body_torque_nm: {1, 1, 1}
      })

    {:ok, plan} = Motion.transition(p, q, Map.put(l, :rigid_body, rigid))

    direct =
      Motion.transition(
        %{p | "angular_velocity_inertial_deg_s" => [0.1, 0, 0]},
        %{q | "angular_velocity_inertial_deg_s" => [0, 0.2, 0]},
        Map.delete(l, :keep_out)
      )

    [plan, direct, Envelope.fixed(m, plan, {0.2, 0.1, 0.3}), AgilityCases.plan(m, 30)]
  end

  @tag :integration
  @tag skip:
         :os.type() != {:unix, :darwin} or
           not String.starts_with?(
             to_string(:erlang.system_info(:system_architecture)),
             "aarch64"
           )
  test "complete pre-migration phase, plan, fixed diagnostic and refusal terms" do
    for {law, phase_hash, plan_hash} <- [
          {:triad, "A6C64DDF804145ED45F7D560EECF43B8CD35F5541EFCD676E4B9378213041355",
           "4492C57CA2506CFEFFA07B5832C464C631305FD4EDF6D8E724381D5A2111ACB6"},
          {:pinv, "85F67A65CC46D1D6F838E0AFA987BDEB0CD65E29F46905074D90ED3100F1742F",
           "CE40C1F62DA737EBD8B869DD9B0489C8E0E8A1598D8721B2C850EADC4CFD5DDD"},
          {:four, "89F1DD6C212A82120E4773F606889121E855912E8C08A087F9A42208F41E917C",
           "09F508E0ABAC3DB4EEF8B82B7BD8F9850F268D62A954825C7C559FDF0DCCD1BC"},
          {:minimax, "52C0E947B81A1D276BABFC40675D340896BF83A91F3D80F4FC7AA7B9EF42E8AB",
           "82BC8B27534EB5B5CC8AF7F87888B610B60B439EBF02F8C5713B5ACED4216C9B"}
        ] do
      assert digest(phases(law)) == phase_hash
      assert digest(plans(law)) == plan_hash
    end

    h = EnvelopeCases.model(:triad, @bias).hardware
    mixed = Motion.Agility.new(%{h | initial: {0.14, -0.06, 0.16}})
    # Ten wheel-refused routes. The first winning leg binds wheel two.
    assert digest(AgilityCases.plan(mixed, 150)) ==
             "CEE5673252236A66B44BB4FDFBB66394F5B4255748B020D657C54C5D3F4742F3"
  end
end
