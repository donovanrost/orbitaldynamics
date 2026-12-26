FROM hexpm/elixir:1.20.4-erlang-29.0.5-debian-trixie-20260824@sha256:933f7359956f0b72919ff929a8583afd0cd5b75c34d241aad618b3216f31f04d AS beam
FROM rust:1.100.0-trixie@sha256:e84068000361bf3d4a5ba2b7647f62893528b1eb9f847d7a23b493f5ce8ea254
COPY --from=beam /usr/local/ /usr/local/
ENV LANG=C.UTF-8 MIX_ENV=test ERL_FLAGS="+S 4" CARGO_BUILD_JOBS=4 MAKEFLAGS=-j2
RUN rustc --version && g++ --version && mix local.hex 2.8.0 --force && mix local.rebar --force

# Platform manifests in the pinned indexes (linux/arm64, linux/amd64).
# Elixir arm64 sha256:8096874670d896011033f8a45861b3e2f013974f9d46ec0e9ee64a875a186675
# Elixir amd64 sha256:42c75cbf35df98261f56dcc5bd47cd27d1dd75ed4c9083ff20058e84962e4424
# Rust arm64 sha256:5e152e7f94073f13c31dfe32c7ae396116ca0735eb1ae4096f62ea86a7d4de73
# Rust amd64 sha256:1e626a07e55b67d7fe19de7a590519e0cf4b75cf3788b058fa75cf4d599d9b5a
