#!/bin/sh
# P5h item 1: move the top package's schema_* report specs, capability_catalog spec and identity
# scopes below the top package. Run from the repo root on a clean tree.
set -e
D=packages/orbital_dynamics/lib/orbital_dynamics
A=packages/orbital_assurance/lib/orbital/assurance/validation
mv_mod() { # src dst Old New
  git mv "$1" "$2"
  perl -pi -e "s/\\b$3\\b/$4/g" "$2"
}
mv_mod $D/schema/report.ex $A/schema_report.ex 'OrbitalDynamics\.Schema\.Report' 'Orbital.Assurance.Validation.SchemaReport'
mv_mod $D/schema/migration_report.ex $A/schema_migration_report.ex 'OrbitalDynamics\.Schema\.MigrationReport' 'Orbital.Assurance.Validation.SchemaMigrationReport'
mv_mod $D/schema/migration_report_spec.ex $A/schema_migration_report_spec.ex 'OrbitalDynamics\.Schema\.MigrationReportSpec' 'Orbital.Assurance.Validation.SchemaMigrationReportSpec'
mv_mod $D/schema/validation_report_spec.ex $A/schema_validation_report_spec.ex 'OrbitalDynamics\.Schema\.ValidationReportSpec' 'Orbital.Assurance.Validation.SchemaValidationReportSpec'
mv_mod $D/schema/validation_batch_report_spec.ex $A/schema_validation_batch_report_spec.ex 'OrbitalDynamics\.Schema\.ValidationBatchReportSpec' 'Orbital.Assurance.Validation.SchemaValidationBatchReportSpec'
mv_mod $D/capability_catalog_spec.ex packages/orbital_artifact/lib/orbital/artifact/capability_catalog_spec.ex 'OrbitalDynamics\.CapabilityCatalogSpec' 'Orbital.Artifact.CapabilityCatalogSpec'
mv_mod $D/schema/identity_scopes.ex packages/orbital_campaign/lib/orbital/campaign/identity_scopes.ex 'OrbitalDynamics\.Schema\.IdentityScopes' 'Orbital.Campaign.IdentityScopes'
git rm -q $D/spec_catalog.ex
# cross references among the moved modules
perl -pi -e 's/\bOrbitalDynamics\.Schema\.MigrationReport\b/Orbital.Assurance.Validation.SchemaMigrationReport/g; s/\bOrbitalDynamics\.Schema\.ValidationReportSpec\b/Orbital.Assurance.Validation.SchemaValidationReportSpec/g; s/`OrbitalDynamics\.Schema\.validate_artifact\/2`/`Orbital.Artifact.Catalog.validate\/2`/' $A/schema_*.ex
perl -pi -e 's/nested\(ValidationReportSpec\)/nested(SchemaValidationReportSpec)/' $A/schema_validation_batch_report_spec.ex
