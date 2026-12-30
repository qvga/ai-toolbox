# syntax=docker/dockerfile:1
FROM node:24-trixie-slim

# Cache the package index between builds without shipping it in the image.
RUN --mount=type=cache,target=/var/lib/apt/lists,sharing=locked \
    apt-get update -o APT::Update::Error-Mode=any \
    && DEBIAN_FRONTEND=noninteractive apt-get install -y --no-install-recommends \
        bash \
        build-essential \
        ca-certificates \
        curl \
        file \
        git \
        jq \
        patch \
        poppler-utils \
        procps \
        python3 \
        python3-dev \
        python3-venv \
        ripgrep \
        sqlite3 \
        unzip \
        xz-utils \
        zip

# Use the base image's unprivileged account, including for global npm tools.
RUN install -d -o node -g node -m 0700 /workspace
USER node
WORKDIR /workspace
RUN mkdir -p ~/.local/bin && npm config set prefix /home/node/.local
ENV PATH="${PATH}:/home/node/.local/bin"

CMD ["sleep", "infinity"]
