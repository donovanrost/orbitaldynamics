#!/bin/sh
# E5: move the study pipeline from orbital_planning (and StudyResultArtifact from orbital_dynamics) to orbital_studies.
set -e
cd "$(dirname "$0")/../../../packages"
P=orbital_planning; S=orbital_studies; D=orbital_dynamics
mv_file() { mkdir -p "$(dirname "$2")"; git mv "$1" "$2"; }
for f in study study_runner study_run study_checkpoint result_set mission_plan; do
  [ -e $P/lib/orbital_dynamics/$f.ex ] && mv_file $P/lib/orbital_dynamics/$f.ex $S/lib/orbital_dynamics/$f.ex
  [ -d $P/lib/orbital_dynamics/$f ] && mv_file $P/lib/orbital_dynamics/$f $S/lib/orbital_dynamics/$f
done
for t in orbital_dynamics.manifest.lint orbital_dynamics.study.report; do
  mv_file $P/lib/mix/tasks/$t.ex $S/lib/mix/tasks/$t.ex
done
# manifest.lint's test needs the Nx propagators, so it moves to orbital_dynamics.
mv_file $P/test/mix/tasks/orbital_dynamics.manifest.lint_test.exs $D/test/mix/tasks/orbital_dynamics.manifest.lint_test.exs
mv_file $P/test/mix/tasks/orbital_dynamics.study.report_test.exs $S/test/mix/tasks/orbital_dynamics.study.report_test.exs
mv_file $P/test/orbital_dynamics/result_set_test.exs $S/test/orbital_dynamics/result_set_test.exs
mv_file $P/test/orbital_dynamics/study_run_test.exs $S/test/orbital_dynamics/study_run_test.exs
mv_file $D/lib/orbital_dynamics/study_result_artifact.ex $S/lib/orbital_dynamics/study_result_artifact.ex
