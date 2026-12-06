# R2: modules that live in orbital_dynamics (top package) but sit under a prefix renamed by R2.
# Identity mappings (longest prefix wins) keep them out of the rename. Remove with R3.
[
  {"OrbitalDynamics.Communications.CommandWindowTest", "OrbitalDynamics.Communications.CommandWindowTest"},
  {"OrbitalDynamics.Communications.ContactAllocationTest", "OrbitalDynamics.Communications.ContactAllocationTest"},
  {"OrbitalDynamics.Communications.ContactContentionTest", "OrbitalDynamics.Communications.ContactContentionTest"},
  {"OrbitalDynamics.Communications.ContactFilterTest", "OrbitalDynamics.Communications.ContactFilterTest"},
  {"OrbitalDynamics.Communications.ContactIntentTest", "OrbitalDynamics.Communications.ContactIntentTest"},
  {"OrbitalDynamics.Communications.DownlinkLinkBudgetTest", "OrbitalDynamics.Communications.DownlinkLinkBudgetTest"},
  {"OrbitalDynamics.Communications.LinkCapacityTest", "OrbitalDynamics.Communications.LinkCapacityTest"},
  {"OrbitalDynamics.Communications.StationCalendarTest", "OrbitalDynamics.Communications.StationCalendarTest"},
  {"OrbitalDynamics.TimelineFeedback.ReportSpec", "OrbitalDynamics.TimelineFeedback.ReportSpec"}
]
