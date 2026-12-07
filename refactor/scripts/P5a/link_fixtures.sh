#!/bin/sh
# usage: link_fixtures.sh PACKAGE DIR... : symlink fixture directories into a package root
set -e
cd "$(git rev-parse --show-toplevel)/packages/$1"; shift
for d in "$@"; do
  [ -e "$d" ] || { ln -s ../orbital_fixtures/$d $d; git add $d; }
done
