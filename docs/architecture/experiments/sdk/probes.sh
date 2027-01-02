#!/bin/sh
set -eu
for client in direct simple; do
    mkdir -p "$client/src/bin"
    file="$client/src/bin/probe.rs"
    probe() {
        {
            echo '#![allow(dead_code, unused_variables, unused_imports)]'
            case $client in
                simple) echo 'use orbit_sdk::*;' ;;
                direct) echo 'use frame_study::*; use orbit_model::*;' ;;
            esac
            cat <<'RS'
#[derive(Clone,Copy,PartialEq,Eq)]
struct Fixed;
type Ground = Frame<Earth, Fixed>;
fn check(context:Context,p:PointKm,d:DisplacementKm,v:VelocityKmPerS,
         spin:Transform<Ground,Space>,ground:At<Ground,State>,space:Sample) {
RS
            printf '    let _ = %s;\n}\nfn main() {}\n' "$2"
        } > "$file"
        if cargo "+$version" check --quiet --offline --locked -p "$client" --bin probe 2>diagnostic; then
            actual=pass
        else
            grep -q '^error\[E0308\]' diagnostic || { cat diagnostic; exit 1; }
            if grep '^error\[' diagnostic | grep -v '^error\[E0308\]'; then cat diagnostic; exit 1; fi
            actual=reject
        fi
        echo "$client $actual $2"
        [ "$actual" = "$1" ] || { cat diagnostic; exit 1; }
    }
    probe pass 'context.orbit(State(p,v))'
    probe reject 'context.orbit(State(v,v))'
    probe reject 'context.orbit(State(d,v))'
    probe pass 'spin.state(ground)'
    probe reject 'spin.state(space)'
    probe pass 'context.bind(space)'
    probe reject 'context.bind(ground)'
    rm "$file"
done
