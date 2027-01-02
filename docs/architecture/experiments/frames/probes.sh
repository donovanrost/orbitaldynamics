#!/bin/sh
# One positive and one negative external use per operation in the temporary project.
set -eu
[ -f src/fixtures.rs ] && [ ! -e src/bin/probe.rs ] || exit 1
mkdir -p src/bin
trap 'rm -f src/bin/probe.rs' EXIT
probe() {
    cat >src/bin/probe.rs <<'RUST'
#![allow(dead_code,unused_variables)]
#[path="../fixtures.rs"] mod fixtures;
use fixtures::*;
use frame_study::*;
type Site = Frame<Station,Itrf>;
type Ground = Frame<Earth,Itrf>;
type Space = Frame<Earth,Gcrf>;
type Camera = Frame<Sensor,Payload>;
type Bus = Frame<Vehicle,Body>;

fn check(site:Transform<Site,Ground>,spin:Transform<Ground,Space>,
         mount:Transform<Camera,Bus>,body:Transform<Bus,Space>,
         station:At<Site,State>,fixed:At<Ground,State>,orbit:At<Space,State>,
         ray:At<Camera,FreeVector>,point:At<Site,PointKm>,delta:At<Site,DisplacementKm>) {
RUST
    printf '    let _ = %s;\n}\nfn main() {}\n' "$2" >>src/bin/probe.rs
    if cargo "+$version" check --quiet --locked --offline --bin probe 2>diagnostic; then
        actual=pass
    else
        grep -q '^error\[E0308\]' diagnostic || { cat diagnostic; exit 1; }
        if grep '^error\[' diagnostic | grep -v '^error\[E0308\]'; then cat diagnostic; exit 1; fi
        actual=reject
        grep -E "expected struct|found struct" diagnostic || cat diagnostic
    fi
    echo "$actual $2"
    [ "$actual" = "$1" ] || exit 1
}
probe pass 'spin.state(fixed)'
probe reject 'spin.state(orbit)'
probe pass 'site.state(station)'
probe reject 'site.state(fixed)'
probe pass 'site.then(spin)'
probe reject 'spin.then(site)'
probe pass 'mount.then(body)'
probe reject 'body.then(mount)'
probe pass 'mount.vector(ray)'
probe reject 'mount.inverse().unwrap().vector(ray)'
probe pass 'site.point(point)'
probe reject 'site.point(delta)'
probe pass 'site.displacement(delta)'
probe reject 'site.displacement(point)'
probe pass 'spin.inverse().unwrap().state(orbit)'
probe reject 'spin.inverse().unwrap().vector(orbit)'
