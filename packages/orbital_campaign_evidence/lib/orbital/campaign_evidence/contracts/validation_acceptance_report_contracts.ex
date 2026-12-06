defmodule Orbital.CampaignEvidence.Contracts.ValidationAcceptanceReportContracts do
  @moduledoc false

  # The model-acceptance and safety-case validators moved into their specs in orbital_assurance
  # (`Orbital.Assurance.Validation.ModelAcceptanceReportSpec`, `SafetyCaseSummarySpec`). Only the
  # shared count-field list stays, for candidate_refresh (C6 removes it).
  defdelegate safety_case_count_fields,
    to: Orbital.Assurance.Validation.SafetyCaseSummarySpec,
    as: :count_fields
end
