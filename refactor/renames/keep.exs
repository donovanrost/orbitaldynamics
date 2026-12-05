# R1: modules that live in orbital_planning / orbital_dynamics but sit under a renamed prefix.
# Identity mappings (longest prefix wins) keep them out of the R1 rename. Remove with R2/R3.
[
  {"OrbitalDynamics.MissionAnalysis.Scheduling.CommandDeliveryTest",
   "OrbitalDynamics.MissionAnalysis.Scheduling.CommandDeliveryTest"},
  {"OrbitalDynamics.ResultSet.ReportTest", "OrbitalDynamics.ResultSet.ReportTest"},
  {"OrbitalDynamics.Study.ManifestTest", "OrbitalDynamics.Study.ManifestTest"},
  {"OrbitalDynamics.StudyResultArtifact.DynamicsExtension",
   "OrbitalDynamics.StudyResultArtifact.DynamicsExtension"}
]
