# Recorded by F8; applied by the rename barrier that moves the Cadence adapter (G3 carves it).
# These modules stay in packages/orbital_dynamics until then.
#
# Not listed (assigned by G1): OrbitalDynamics.HandoffManifest and its children (the generic,
# scheduler-neutral manifest builder/router/conformance, formerly CadenceImport) target
# orbital_review (`Orbital.Review.HandoffManifest.*`); OrbitalDynamics.OperationalReadiness.HandoffGate
# (formerly CadenceImportGate) goes with OperationalReadiness.
[
  {"OrbitalDynamics.Cadence", "Orbital.Cadence"},
  {"OrbitalDynamics.Cadence.Adapter", "Orbital.Cadence.Adapter"},
  {"OrbitalDynamics.Cadence.ConsumerConformance", "Orbital.Cadence.ConsumerConformance"},
  {"OrbitalDynamics.Cadence.ConsumerConformance.Lifecycle", "Orbital.Cadence.ConsumerConformance.Lifecycle"},
  {"OrbitalDynamics.Cadence.OuterAdmission", "Orbital.Cadence.OuterAdmission"},

]
