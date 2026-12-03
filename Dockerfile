# Design rationale and full specification: .github/SPEC.md

# ============================================================
# Stage 1: builder — installs mise, Node 24, pnpm 12
# ============================================================

ARG BASE_IMAGE=docker.io/library/debian:13-slim

FROM ${BASE_IMAGE} AS builder

RUN apt-get update \
    && apt-get install -y --no-install-recommends \
        curl \
        ca-certificates \
    && rm -rf /var/lib/apt/lists/*

ARG MISE_VERSION=v2026.9.5

ENV MISE_DATA_DIR=/usr/local/share/mise
ENV MISE_CONFIG_DIR=/usr/local/share/mise
ENV MISE_CACHE_DIR=/usr/local/share/mise/cache
ENV MISE_INSTALL_PATH=/usr/local/bin/mise
ENV PATH="/usr/local/share/mise/shims:/usr/local/bin:${PATH}"

RUN curl --proto '=https' --proto-redir '=https' \
        --fail --show-error --silent --location https://mise.run | sh

RUN mise use --global node@24 pnpm@12 \
    && mise reshim

ENV NPM_CONFIG_PREFIX=/usr/local
RUN mise exec -- npm install -g typescript@^7

RUN node --version && pnpm --version && tsc --version

# ============================================================
# Stage 2: runtime — minimal, non-root
# ============================================================

FROM ${BASE_IMAGE} AS runtime

RUN apt-get update \
    && apt-get install -y --no-install-recommends \
        bash \
        git \
        ca-certificates \
        libatomic1 \
        libstdc++6 \
    && apt-get clean \
    && rm -rf /var/lib/apt/lists/* /var/cache/apt/* \
               /usr/share/doc/* /usr/share/man/* /usr/share/locale/* \
               /tmp/* /var/tmp/* \
    && rm -f /usr/bin/apt* /usr/bin/dpkg* \
    && rm -rf /etc/apt /var/lib/apt /var/lib/cache /var/lib/log

ARG USERNAME=vscode
ARG USER_UID=1000
ARG USER_GID=$USER_UID

RUN groupadd --gid $USER_GID $USERNAME \
    && useradd --uid $USER_UID --gid $USER_GID -m -s /bin/bash $USERNAME \
    && passwd -l root \
    && usermod -s /usr/sbin/nologin root

RUN mkdir -p \
      /home/$USERNAME/.local/share/pnpm/store \
      /home/$USERNAME/.local/share/pnpm/virtual-store \
      /home/$USERNAME/.local/state/mise \
    && chown -R $USERNAME:$USERNAME /home/$USERNAME

COPY --from=builder /usr/local/share/mise /usr/local/share/mise
COPY --from=builder /usr/local/bin/mise /usr/local/bin/mise
COPY --from=builder /usr/local/lib/node_modules /usr/local/lib/node_modules
COPY --from=builder /usr/local/bin/tsc /usr/local/bin/tsc

RUN rm -rf /usr/local/share/mise/cache \
    && mkdir -p /usr/local/share/mise/cache \
    && chown -R $USERNAME:$USERNAME /usr/local/share/mise/cache

ENV MISE_DATA_DIR=/usr/local/share/mise
ENV MISE_CONFIG_DIR=/usr/local/share/mise
ENV MISE_CACHE_DIR=/usr/local/share/mise/cache
ENV PNPM_HOME=/home/$USERNAME/.local/share/pnpm
ENV PATH="/usr/local/share/mise/shims:/usr/local/bin:$PNPM_HOME:${PATH}"

RUN { \
      echo 'export PATH="/usr/local/share/mise/shims:/usr/local/bin:$PNPM_HOME:$PATH"'; \
      echo 'eval "$(mise activate bash)"'; \
    } | tee -a /home/$USERNAME/.bashrc /home/$USERNAME/.profile >/dev/null \
    && chown $USERNAME:$USERNAME /home/$USERNAME/.bashrc /home/$USERNAME/.profile

RUN install -d -o $USERNAME -g $USERNAME /workspace/node_modules

USER $USERNAME
WORKDIR /workspace

CMD ["/bin/bash"]