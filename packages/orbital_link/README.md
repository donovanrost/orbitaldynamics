# orbital_link

Compute reciprocal antenna gain, polarization coupling and point-geometry budgets for a fixed one-way downlink mode. Gain is absolute in dBi. A pointing or polarization loss is a positive quantity in dB.

## Sample an antenna

```elixir
alias Orbital.Link.{Antenna, Polarization}
alias Orbital.Link.Antenna.{Mount, Table}
alias Orbital.Link.DownlinkLinkBudget.AntennaTerms

patch = Antenna.cosine_hpbw(6, 80, -20)
mount = Mount.prepare({1, 0, 0, 0})
toward_station = Mount.direction(mount, {1, 0, 0})
Antenna.gain_dbi(patch, toward_station)  # -20 dBi at 90° off boresight

wave = Polarization.state(:rhcp, 3)
coupling = Polarization.plf(wave, Polarization.state(:rhcp), 0)
{:ok, terms} = AntennaTerms.fold({patch, toward_station},
  {Antenna.isotropic(3), {0, 0, 1}}, coupling, 1.5)
```

Use `terms.transmit_gain_dbi` and `terms.receive_gain_dbi` as peak gains in `DownlinkLinkBudget.build/2`, and `terms.explicit_losses_db` as its **total** loss. The helper includes the 1.5 dB supplied above exactly once. Its breakdown preserves both pointing losses and polarization loss. The budget's EIRP field then uses the transmit peak. For directional EIRP use `AntennaTerms.eirp_dbw/3` with the sampled gain. `g_over_t_db_k/2` uses the supplied system noise temperature at that look direction. Orthogonal polarization gives `{:error, :no_link}`. A peak or total outside the budget's declared envelope returns a distinct error.

Angles are degrees. Boresight is +Z. Azimuth runs from +X toward +Y. Each gain lookup takes a unit vector **from that terminal toward its peer**. Express attitude and mount in one common frame before preparing a rotation. For a ground terminal this can be the local ENU frame. For polarization, use one Tx-to-Rx propagation direction for both matched-wave states. Supply major-axis references in that common frame using `Mount.reference/2`. `Polarization.relative_tilt/4` gives the projected wave-minus-receiver axis angle, including any supplied Faraday rotation. An undefined transverse axis yields an error. `plf_bounds/2` gives best and worst coupling when roll is unknown.

## Patterns and files

Options include constant gain, forward cosine power, circular Gaussian and sampled data. The cosine HPBW is the full width at half power (3.0103 dB down). The Gaussian has 3.000 dB loss at half its specified width. For a dish, aperture efficiency and diameter determine boresight gain, and the empirical beamwidth coefficient is adjustable. Analytic floors approximate the far sidelobes. All models describe one frequency and omit off-axis changes in axial ratio, cross-polar patterns, blockage, mutual coupling and near-field effects.

```elixir
{:ok, cut} = Table.from_csv("theta_deg,gain_dbi\n0,6\n90,-12\n180,-20\n")
Antenna.gain_dbi(cut, 45, 270)  # -3 dBi
```

Use the `theta_deg,phi_deg,gain_dbi` header for a regular full-sphere grid, and `realized_gain_dbi` when gains already include impedance mismatch. Both quantities must represent total gain summed over polarization components. Avoid counting impedance or polarization mismatch twice. Gains interpolate in dB across the azimuth seam. The table retains the source SHA-256. See `Orbital.Link.Antenna.Table` for coverage, pole and size requirements.

The [example antenna catalog](priv/examples/antenna_catalog) contains independently usable S-band patch and X-band dish records with source documents, a measured-pattern example and scalar model bindings. Load its member bytes with `Orbital.Components.Catalog.layer/2` using layer ID and namespace `antenna`, then compose and resolve the desired binding. Pass the binding's variant and resolved map to `Antenna.Component.pattern/2`. Use `Component.fidelity_declarations/0` for a fidelity report. Confirm the operating frequency against the source record. The dish's measured G/T and noise temperature are distinct sourced facts.

## Workspace dependencies

`orbital_artifact` and `orbital_foundation`. The package provides its budget contract via `Orbital.Link.ArtifactCatalog`.

## Tests

```sh
tools/test orbital_link
tools/gate orbital_link
```
