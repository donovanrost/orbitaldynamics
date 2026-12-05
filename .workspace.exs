[
  ignore_paths: [
    "deps",
    "tmp",
    "packages/orbital_core/deps",
    "packages/orbital_core/tmp",
    "packages/orbital_planning/deps",
    "packages/orbital_planning/tmp",
    "packages/orbital_dynamics/deps",
    "packages/orbital_dynamics/tmp",
    "apps/orbital_workbench/deps",
    "apps/orbital_workbench/tmp"
  ],
  checks: [
    [
      id: :standalone_library,
      module: Workspace.Checks.EnforceBoundaries,
      description: "The standalone libraries cannot depend on applications",
      opts: [tag: :library, forbidden_tags: [:application]]
    ]
  ]
]
