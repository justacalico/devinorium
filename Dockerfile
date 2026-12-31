# syntax=docker/dockerfile:1

# Devinorium all-in-one image: Flutter web bundle -> Rust binary -> slim
# runtime. The frontend is built in a dedicated stage because the backend
# embeds frontend/dist/ at compile time via include_dir!.

# No reliable versioned Flutter image exists, so install the same pinned
# release the CI workflow builds with.
FROM debian:bookworm-slim AS frontend
ARG FLUTTER_VERSION=3.44.9
RUN apt-get update \
    && apt-get install -y --no-install-recommends \
        ca-certificates \
        curl \
        git \
        unzip \
        xz-utils \
    && rm -rf /var/lib/apt/lists/* \
    && git clone --depth 1 --branch "$FLUTTER_VERSION" \
        https://github.com/flutter/flutter.git /opt/flutter
ENV PATH="/opt/flutter/bin:$PATH"
RUN flutter precache --web
WORKDIR /app
COPY flutter/pubspec.yaml flutter/pubspec.* flutter/
RUN cd flutter && flutter pub get
COPY flutter/ flutter/
COPY scripts/build-flutter.sh scripts/build-flutter.sh
RUN bash scripts/build-flutter.sh

FROM rust:1.88-slim-bookworm AS backend
RUN apt-get update \
    && apt-get install -y --no-install-recommends \
        clang \
        cmake \
        g++ \
        libclang-dev \
        libdrm-dev \
        libegl-dev \
        libgbm-dev \
        libpipewire-0.3-dev \
        libspa-0.2-dev \
        libwayland-dev \
        libxcb-randr0-dev \
        libxcb-render0-dev \
        libxcb1-dev \
        libxkbcommon-dev \
        make \
        pkg-config \
    && rm -rf /var/lib/apt/lists/*
WORKDIR /app
COPY Cargo.toml Cargo.lock ./
COPY src/ src/
COPY migrations/ migrations/
COPY --from=frontend /app/frontend/dist/ frontend/dist/
RUN cargo build --release --locked

FROM debian:bookworm-slim
# git: repository clone/worktree operations. openssh-client: SSH remotes.
# ca-certificates: HTTPS remotes and registry checks from git/curl calls.
RUN apt-get update \
    && apt-get install -y --no-install-recommends \
        ca-certificates \
        git \
        libdrm2 \
        libegl1 \
        libgbm1 \
        libpipewire-0.3-0 \
        libspa-0.2-0 \
        libstdc++6 \
        libwayland-client0 \
        libwayland-server0 \
        libxcb-randr0 \
        libxcb-render0 \
        libxcb1 \
        libxkbcommon0 \
        openssh-client \
    && rm -rf /var/lib/apt/lists/* \
    && useradd --system --create-home --shell /usr/sbin/nologin devinorium
COPY --from=backend /app/target/release/devinorium /usr/local/bin/devinorium
USER devinorium
WORKDIR /home/devinorium
EXPOSE 7878
VOLUME ["/home/devinorium/data"]
ENTRYPOINT ["devinorium", "--data-dir", "/home/devinorium/data", "--host", "0.0.0.0", "--port", "7878"]
