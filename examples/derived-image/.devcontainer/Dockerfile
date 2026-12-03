# Per-project toolchain pattern (unverified): https://github.com/lvnacy-containers/node-devcontainer/blob/main/.github/SPEC.md#7-derived-images-per-project-toolchains
ARG BASE_IMAGE=docker.io/lvnacy/node-devcontainer:latest

FROM ${BASE_IMAGE}

ARG USERNAME=vscode

USER root
WORKDIR /tmp/toolchain
COPY mise.toml ./
RUN mise trust \
    && mise install \
    && chown -R $USERNAME:$USERNAME /usr/local/share/mise/cache

WORKDIR /workspace
USER $USERNAME