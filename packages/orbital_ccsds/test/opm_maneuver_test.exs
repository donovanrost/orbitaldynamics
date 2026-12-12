defmodule Orbital.Ccsds.OpmManeuverTest do
  use ExUnit.Case, async: true
  alias Orbital.Ccsds.Opm

  test "an OPM impulse round-trips through the propagator representation" do
    {:ok, msg} = Opm.decode(File.read!("test/fixtures/g02.kvn"))
    [seg] = msg.segments
    [finite, imp] = seg.maneuvers

    assert {:error, :finite_maneuver_direction_law_unspecified} =
             Opm.to_burn(finite, seg.metadata, :finite, [])

    {:ok, b} = Opm.to_burn(imp, seg.metadata, :trim, derive_isp: true, pre_burn_mass_kg: 500)
    assert b.axes == :rtn
    assert b.delta_v_km_s == {0.001015, -0.001873, 0.0}
    {:ok, block} = Opm.from_burn(b, seg.metadata, pre_burn_mass_kg: 500)
    assert_in_delta block.fields["MAN_DELTA_MASS"], imp.fields["MAN_DELTA_MASS"], 1.0e-12
    output = %{msg | segments: [%{seg | maneuvers: [block]}]}

    for format <- [:kvn, :xml] do
      {:ok, bytes} = Opm.encode(output, format: format)
      {:ok, decoded} = Opm.decode(bytes)
      [segment] = decoded.segments

      assert {:ok, ^b} =
               Opm.to_burn(hd(segment.maneuvers), segment.metadata, :trim, isp_s: b.isp_s)
    end
  end
end
