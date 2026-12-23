# Orbital.Attitude

Body-to-inertial pointing and constrained spacecraft motion. `Alignment` resolves
a boresight and roll reference through the payload mount. `Motion` builds bounded
transitions and evaluates analytic phases. `Wheels` computes rotor momentum and
motor torque from body kinematics and the configured allocation.

Run `tools/test orbital_attitude` from the repository root.
