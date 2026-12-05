defmodule Orbital.Lineage do
  @moduledoc """
  The lineage engine: how the reports of an upstream family flow through the evidence stages.

  A *family* is one kind of upstream report (a link capacity report, a contact allocation
  report, ...). Each family passes through the same stages; this package holds the generic
  machinery of every stage and no knowledge of any family. A family is described as plain data,
  one declaration per stage, by the application that owns the family.

  | stage | engine | what a declaration says |
  |---|---|---|
  | `collect` | `Orbital.Lineage.Collect` | where a family's reports live in a container, which values are reports, how review rows rebuild one |
  | `summary` | `Orbital.Lineage.Aggregate` | `{field, merge kind, reader}` per summary field |
  | `provenance` | `Orbital.Lineage.Project`, `Orbital.Lineage.Flags` | prefixed projection fields, copied fields, pressure flags |
  | `risk` | `Orbital.Lineage.Risk` | risk rows built from a provenance summary |
  | `branches` | `Orbital.Lineage.Branch` | branch and event shapes built from report rows |
  | `risk_context` | `Orbital.Lineage.Context` | which risks belong to the family, which risk fields are collected |
  | `review_rows` / `handoff_rows` | `Orbital.Lineage.Rows` | passthrough and computed fields of a row |

  `Orbital.Lineage.Profile` carries the application vocabulary (container scopes, wrapping
  artifact keys, review container kinds, trust-boundary policy) so the engine names none.
  """
end
