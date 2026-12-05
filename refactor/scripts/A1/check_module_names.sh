#!/bin/sh
# A1: list module-name strings in lib/ code (excluding tests and deps). Expected output: only the
# DEC-A1-3 residuals (Identifier's own `"Elixir." <>` check and AuthorityContext term evidence).
cd "$(git rev-parse --show-toplevel)" || exit 1
grep -rnE 'inspect\(__MODULE__\)|to_string\(__MODULE__\)|Atom\.to_string\(__MODULE__\)|"#\{__MODULE__\}"|"(OrbitalDynamics|Elixir)\.' packages --include='*.ex' \
  | grep -v -e '/test/' -e '/deps/' -e '/_build/' -e 'artifact/identifier.ex'
grep -n 'Atom.to_string(module)' packages/orbital_planning/lib/orbital_dynamics/authority_context.ex
