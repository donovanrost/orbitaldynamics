#!/bin/sh
# P5a: move the shared checked-in fixtures into packages/orbital_fixtures and leave a relative
# symlink at the old place (packages/orbital_dynamics/<dir> -> ../orbital_fixtures/<dir>).
# Other packages link the directories their tests read with link_fixtures.sh.
set -e
cd "$(git rev-parse --show-toplevel)/packages"
for d in study_results studies schemas; do
  if [ ! -L orbital_dynamics/$d ]; then
    git mv orbital_dynamics/$d orbital_fixtures/$d
    ln -s ../orbital_fixtures/$d orbital_dynamics/$d
    git add orbital_dynamics/$d
  fi
done
