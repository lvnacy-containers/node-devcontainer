# node-devcontainer Specification

Status: Unreleased (describes `Dockerfile` and `.github/workflows/container-build-push.yml` as of this commit)
Last updated: 2026-11-08

This is the authoritative description of what the image contains, why the Dockerfile is written the way it is, and how CI builds and publishes it. The Dockerfile carries no commentary of its own; the rationale lives here. If you change the Dockerfile or the workflow, change this document in the same commit.

## Contents

1. [Scope and goals](#1-scope-and-goals)
2. [Image contract](#2-image-contract)
3. [Dockerfile specification](#3-dockerfile-specification)
4. [Reference tables](#4-reference-tables)
5. [CI workflow specification](#5-ci-workflow-specification)
6. [Runtime compatibility](#6-runtime-compatibility)
7. [Derived images](#7-derived-images-per-project-toolchains)
8. [Verification checklist](#8-verification-checklist)
9. [Known limitations](#9-known-limitations)
10. [Maintenance](#10-maintenance)

---

## 1. Scope and goals

### Goals

1. A Node.js development environment usable as a VS Code Dev Container.
2. A plain OCI image. Nothing about building or running it may require a Docker-specific feature.
3. A small attack surface: non-root user, no package manager at runtime, no build tooling in the final image.
4. A deterministic toolchain: tool versions are pinned and installers are never fetched from a moving target.
5. Multi-architecture: `linux/amd64` and `linux/arm64`.

### Non-goals

- A production runtime image. A distroless production image may be built from this repository later (see [3.4.2](#342-why-the-runtime-stage-is-not-distroless)).
- Installing additional runtimes or tool versions inside a running container. The supported alternative is a derived image ([7](#7-derived-images-per-project-toolchains)).
- Multi-container (Compose) environments.
- Driving the image from the Dev Containers extension on runtimes that do not expose the Docker Engine API.

---

## 2. Image contract

Everything in this section is the public interface of the image. Changing it is a breaking change (see [10.4](#104-versioning)).

| Property | Value |
| --- | --- |
| Base image | Debian 13 slim (`BASE_IMAGE`), used for both stages |
| Platforms | `linux/amd64`, `linux/arm64` |
| Default user | `vscode`, UID 1000, GID 1000 (build args `USERNAME`, `USER_UID`, `USER_GID`) |
| Root account | Password locked, login shell `/usr/sbin/nologin` |
| Working directory | `/workspace` |
| Default command | `/bin/bash` |
| Node.js | Major 24, installed by mise |
| pnpm | Major 12, installed by mise |
| TypeScript | `^7`, installed globally; `tsc` at `/usr/local/bin/tsc` |
| mise | `v2026.9.5` (`MISE_VERSION`), at `/usr/local/bin/mise` |
| Included tools | `bash`, `git`, `ca-certificates` |
| Package manager | None: the `apt*` and `dpkg*` binaries are removed |
| Toolchain location | Under `/usr/local`, owned by root, read-only for `vscode` |

Registries and tags are specified in [5.5](#55-registries-and-tags).

---

## 3. Dockerfile specification

The Dockerfile is a two-stage build. The builder stage installs the toolchain; the runtime stage is assembled from a clean base and receives only the four paths listed in [3.4.5](#345-copying-the-toolchain).

### 3.1 Authoring rules

These constraints keep the file buildable by any OCI builder.

1. **No BuildKit-only syntax.** No `# syntax=` directive, heredocs, `RUN --mount`, or similar. A `# syntax=docker/dockerfile:1` line makes every build fetch a frontend image from Docker Hub and is ignored by Podman/Buildah. Nothing in the file needs it.
2. **Fully qualified image references.** Short names such as `debian:13-slim` resolve differently across runtimes; Podman can prompt or fail on them.
3. **POSIX `sh` only inside `RUN`.** `/bin/sh` is dash on Debian, which does not perform brace expansion (`{a,b,c}`). Paths are spelled out.
4. **No commentary in the Dockerfile.** Rationale belongs in this document. The single header comment pointing here is the only exception.

### 3.2 Global build argument

```dockerfile
ARG BASE_IMAGE=docker.io/library/debian:13-slim
```

Declared before the first `FROM`, so it is in scope only for the `FROM` lines. Both stages use the same base, so binaries installed in the builder run against the same libc in the runtime stage. Override it to build from a mirror or another registry.

### 3.3 Stage 1: `builder`

Purpose: install mise, Node.js, pnpm and TypeScript. Nothing from this stage reaches the final image except the paths copied in [3.4.5](#345-copying-the-toolchain).

#### 3.3.1 Build prerequisites

`curl` and `ca-certificates` are installed with `--no-install-recommends`, and the apt lists are deleted in the same `RUN` so they never persist in a layer. They exist only to download the mise installer.

#### 3.3.2 mise version pin and directories

```dockerfile
ARG MISE_VERSION=v2026.9.5
```

The version is pinned instead of tracking "latest". Piping an installer to a shell from a moving target is how builds become irreproducible and hard to debug later. Bump the value deliberately (see [10.2](#102-bumping-pins)). The installer reads `MISE_VERSION` from the environment, and build arguments are visible to `RUN` commands.

| Variable | Value | Purpose |
| --- | --- | --- |
| `MISE_DATA_DIR` | `/usr/local/share/mise` | Installed tools and shims |
| `MISE_CONFIG_DIR` | `/usr/local/share/mise` | Holds `config.toml` with the global version pins |
| `MISE_CACHE_DIR` | `/usr/local/share/mise/cache` | Download and lookup cache |
| `MISE_INSTALL_PATH` | `/usr/local/bin/mise` | Where the installer puts the binary |
| `PATH` | `/usr/local/share/mise/shims:/usr/local/bin:${PATH}` | Shims first, so shimmed tools win |

**Why system-level directories.** These are deliberately not under `$HOME`. VS Code frequently bind-mounts or overlays parts of the user's home directory, and anything mise installed under `~/.local/share/mise` would be silently hidden behind that mount. Under `/usr/local`, the toolchain survives whatever is mounted over `/home/vscode`. See the [mise Docker cookbook](https://mise.jdx.dev/mise-cookbook/docker.html).

#### 3.3.3 mise installer

```dockerfile
RUN curl --proto '=https' --proto-redir '=https' \
        --fail --show-error --silent --location https://mise.run | sh
```

`--proto` and `--proto-redir` restrict the request and any redirects to HTTPS. `--fail` turns HTTP errors into a build failure, and `--show-error --silent` keeps the log clean while still reporting failures.

#### 3.3.4 Node.js and pnpm

```dockerfile
RUN mise use --global node@24 pnpm@12 \
    && mise reshim
```

- `mise use --global` both installs the tools and writes the version pins into `$MISE_CONFIG_DIR/config.toml`. Every shell, interactive or not, then resolves the same versions with no further configuration.
- pnpm is installed from pnpm's own release binaries through mise's `aqua` backend, rather than by piping `get.pnpm.io/install.sh` through a shell.
- Only the **major** versions are pinned. Patch and minor releases float at build time, which is how the weekly rebuild (see [5.1](#51-triggers)) picks up security fixes.
- `mise reshim` regenerates the shims.

#### 3.3.5 TypeScript 7 and the toolchain check

```dockerfile
ENV NPM_CONFIG_PREFIX=/usr/local
RUN mise exec -- npm install -g typescript@^7
RUN node --version && pnpm --version && tsc --version
```

- TypeScript 7 is the Go-native compiler, stable since July 2026. It is installed globally for a fast typecheck path. For anything TypeScript 7 does not fully support yet, install an earlier version (for example 6.x) per project in `node_modules`.
- **Why `NPM_CONFIG_PREFIX=/usr/local`.** `npm install -g` normally writes next to whichever `node` binary is active, which here would be somewhere under mise's install directory. That path only resolves at runtime if the calling shell has mise activated. That is fine in an interactive terminal but not guaranteed for devcontainer `postCreateCommand` / `postStartCommand`, which run in a plain non-interactive shell. With the prefix forced to `/usr/local`, `tsc` lands in `/usr/local/bin`, which is unconditionally on `PATH`: no activation, no shim lookup.
- `NPM_CONFIG_PREFIX` is set in the builder only. It is not part of the runtime environment ([4.2](#42-environment-variables)).
- The final `RUN` fails the build if any of the three tools does not resolve, so a broken toolchain is never shipped.

### 3.4 Stage 2: `runtime`

Purpose: the image people run. It starts from a clean base and receives only the toolchain.

#### 3.4.1 Packages and hardening

```dockerfile
RUN apt-get update \
    && apt-get install -y --no-install-recommends bash git ca-certificates libatomic1 libstdc++6 \
    && apt-get clean \
    && rm -rf ... \
    && rm -f /usr/bin/apt* /usr/bin/dpkg* \
    && rm -rf /etc/apt /var/lib/apt /var/lib/cache /var/lib/log
```

(Abbreviated; the Dockerfile has the full command.)

| Package | Why |
| --- | --- |
| `bash` | VS Code's remote server needs a real shell; also the login shell for `vscode` |
| `git` | A functional requirement for a development container |
| `ca-certificates` | TLS for git, pnpm and Node.js |
| `libatomic1`, `libstdc++6` | Shared libraries the prebuilt Node.js binaries need at runtime |

Everything happens in one `RUN` so no intermediate layer retains packages or caches.

Cleanup, in order:

1. `apt-get clean`, then remove apt lists and caches, package docs, man pages, locales, and `/tmp` and `/var/tmp` contents.
2. **Remove the package-manager binaries.** `/usr/bin/apt*` and `/usr/bin/dpkg*` go, so nothing in a running container can install more packages.
3. **Keep the dpkg database.** `/var/lib/dpkg` is left in place so vulnerability scanners (Trivy, Grype, Docker Scout) can still inventory installed packages. Note that `dpkg -l` itself is unavailable because the binary is removed; read `/var/lib/dpkg/status` directly if you need to audit by hand.
4. Remove `/etc/apt` and the apt state directories.

#### 3.4.2 Why the runtime stage is not distroless

VS Code Remote / Dev Containers injects and runs its own server process inside the container. That requires a POSIX shell, `tar`, and coreutils to unpack it and keep it alive, which is exactly what distroless images remove. Distroless is a good fit for a *production* image built from this same repository, but a poor fit for the interactive development container.

This stage delivers most of the same hardening (small final image, no build tooling, no package-manager binaries) without breaking the IDE.

#### 3.4.3 The non-root user

```dockerfile
ARG USERNAME=vscode
ARG USER_UID=1000
ARG USER_GID=$USER_UID

RUN groupadd --gid $USER_GID $USERNAME \
    && useradd --uid $USER_UID --gid $USER_GID -m -s /bin/bash $USERNAME \
    && passwd -l root \
    && usermod -s /usr/sbin/nologin root
```

- The name `vscode` is not required by VS Code or the Dev Containers specification, and user and group names don't matter on Linux. It is the image's default, familiar from some of Microsoft's own images (others use `node`). Because the image sets `USER`, a `devcontainer.json` that omits `remoteUser` runs tools as this user. Consumers may still reference the name (a `remoteUser` setting, paths under `/home/vscode`), so it is part of the [image contract](#2-image-contract): changing the default is a breaking change. Use `USERNAME` to build a variant with another name.
- On Linux, the Dev Containers `updateRemoteUserUID` option (default `true`) only takes effect when `remoteUser` or `containerUser` is specified. To have the UID adjusted automatically to match the host user, set `remoteUser` to this user in `devcontainer.json`.
- `passwd -l root` and the `nologin` shell mean there is no interactive root account in the running container. This does **not** stop a runtime from starting the container as root explicitly (`--user 0`); it only removes root as a login target.
- Override `USER_UID` / `USER_GID` at build time to match the host user when bind-mount ownership matters.

#### 3.4.4 Pre-created home directories

```dockerfile
RUN mkdir -p \
      /home/$USERNAME/.local/share/pnpm/store \
      /home/$USERNAME/.local/share/pnpm/virtual-store \
      /home/$USERNAME/.local/state/mise \
    && chown -R $USERNAME:$USERNAME /home/$USERNAME
```

These are the paths pnpm and mise write to at runtime. They are created and owned by `vscode` **before** anything can be mounted over them.

The reason is specific to the Dev Containers setup, where `devcontainer.json` mounts a named volume at `/home/vscode/.local/share/pnpm/store`. If that directory does not exist in the image, the runtime creates it, and its missing parents (`.local`, `.local/share`), as root the first time the volume attaches. Everything else under `.local` (mise's tracked-config state, pnpm's virtual store) then inherits a non-writable, root-owned ancestor and fails with `EACCES`, even though it has nothing to do with the volume.

Creating and owning the full tree in the image means:

1. `vscode` owns the parents before the runtime needs to auto-create them.
2. Docker's volume "copy-up" behaviour seeds a fresh named volume with this directory's existing ownership, so the mounted store is writable too.

Point 2 is Docker behaviour. Other runtimes may not seed ownership the same way; see [6](#6-runtime-compatibility) and [8](#8-verification-checklist).

#### 3.4.5 Copying the toolchain

```dockerfile
COPY --from=builder /usr/local/share/mise /usr/local/share/mise
COPY --from=builder /usr/local/bin/mise /usr/local/bin/mise
COPY --from=builder /usr/local/lib/node_modules /usr/local/lib/node_modules
COPY --from=builder /usr/local/bin/tsc /usr/local/bin/tsc
```

These four paths are the entire toolchain. They stay owned by root, so `vscode` has read and execute access only and can never modify the installed binaries or `config.toml`. That is why there is no `COPY --chown`, and why there is no risk of the development user tampering with the toolchain.

#### 3.4.6 The mise cache exception

```dockerfile
RUN rm -rf /usr/local/share/mise/cache \
    && mkdir -p /usr/local/share/mise/cache \
    && chown -R $USERNAME:$USERNAME /usr/local/share/mise/cache
```

The cache directory is not build-time-immutable toolchain data. It is runtime scratch space that mise rewrites every time a shim resolves a tool (bin-path lookups and similar). Locking it down together with the installs, shims and config would be too broad, so it is reset and re-owned as a single subdirectory. `vscode` can use mise without gaining write access to the installed binaries or `config.toml` beside it.

#### 3.4.7 Runtime environment

The same `MISE_*` variables as [3.3.2](#332-mise-version-pin-and-directories) are set again (the builder's `ENV` does not carry over), plus `PNPM_HOME=/home/$USERNAME/.local/share/pnpm`. `PATH` becomes:

```
/usr/local/share/mise/shims:/usr/local/bin:$PNPM_HOME:$PATH
```

`PNPM_HOME` is on `PATH` and writable, so it is the supported home for user-level global tools (`pnpm add -g`).

#### 3.4.8 Interactive shell setup

```dockerfile
RUN { echo '...PATH export...'; echo 'eval "$(mise activate bash)"'; } \
    | tee -a /home/$USERNAME/.bashrc /home/$USERNAME/.profile >/dev/null \
    && chown $USERNAME:$USERNAME /home/$USERNAME/.bashrc /home/$USERNAME/.profile
```

A convenience for terminals: it re-exports `PATH` and activates mise so that mise's environment and task features work, beyond the baked-in shim `PATH`. It is not load-bearing. The image-level `ENV` ([3.4.7](#347-runtime-environment)) is what non-interactive processes rely on, and `~/.bashrc` / `~/.profile` live under `$HOME`, which may be mounted over.

#### 3.4.9 Volume mount wiring

```dockerfile
RUN install -d -o $USERNAME -g $USERNAME /workspace/node_modules
```

The image creates `/workspace/node_modules` and sets its owner to `$USERNAME`. This directory is the mount target for the `node_modules` volume and must be writable by the runtime user so `pnpm` can install packages there.

#### 3.4.10 Entrypoint

```dockerfile
USER $USERNAME
WORKDIR /workspace
CMD ["/bin/bash"]
```

The image runs as `vscode` by default. `/workspace` is where the documented `run` commands mount the project; Dev Containers mounts the project at its own `workspaceFolder` unless configured otherwise. There is no `ENTRYPOINT`.

---

## 4. Reference tables

### 4.1 Build arguments

| Argument | Scope | Default | Purpose |
| --- | --- | --- | --- |
| `BASE_IMAGE` | Global (`FROM` lines) | `docker.io/library/debian:13-slim` | Base for both stages |
| `MISE_VERSION` | Builder | `v2026.9.5` | mise release to install |
| `USERNAME` | Runtime | `vscode` | Name of the non-root user and group |
| `USER_UID` | Runtime | `1000` | UID of the user |
| `USER_GID` | Runtime | `$USER_UID` | GID of the user |

Node.js, pnpm and TypeScript versions are not build arguments; they are pinned in the `RUN` instructions ([10.2](#102-bumping-pins)).

### 4.2 Environment variables

| Variable | Builder | Runtime | Value |
| --- | :---: | :---: | --- |
| `MISE_DATA_DIR` | yes | yes | `/usr/local/share/mise` |
| `MISE_CONFIG_DIR` | yes | yes | `/usr/local/share/mise` |
| `MISE_CACHE_DIR` | yes | yes | `/usr/local/share/mise/cache` |
| `MISE_INSTALL_PATH` | yes | no | `/usr/local/bin/mise` |
| `NPM_CONFIG_PREFIX` | yes | no | `/usr/local` |
| `PNPM_HOME` | no | yes | `/home/$USERNAME/.local/share/pnpm` |
| `PATH` | yes | yes | See [3.3.2](#332-mise-version-pin-and-directories) and [3.4.7](#347-runtime-environment) |

### 4.3 Filesystem layout (runtime image)

| Path | Owner | `vscode` access | Purpose |
| --- | --- | --- | --- |
| `/usr/local/bin/mise` | root | read, execute | mise binary |
| `/usr/local/bin/tsc` | root | read, execute | TypeScript compiler entry point |
| `/usr/local/lib/node_modules` | root | read, execute | Globally installed npm packages (TypeScript) |
| `/usr/local/share/mise` | root | read, execute | Installed tools, shims, `config.toml` |
| `/usr/local/share/mise/cache` | `vscode` | read, write | mise runtime scratch space |
| `/home/vscode` | `vscode` | read, write | Home directory |
| `/home/vscode/.local/share/pnpm/store` | `vscode` | read, write | pnpm content store; named-volume mount point |
| `/home/vscode/.local/share/pnpm/virtual-store` | `vscode` | read, write | pnpm virtual store |
| `/home/vscode/.local/state/mise` | `vscode` | read, write | mise state |
| `/workspace` | n/a | n/a | Working directory; bind-mount the project here |
| `/var/lib/dpkg` | root | read | Package database, kept for scanners |

---

## 5. CI workflow specification

File: `.github/workflows/container-build-push.yml`. Name: **Build and Push Docker Image**. The workflow is part of the public repository only.

### 5.1 Triggers

| Trigger | Condition | Effect |
| --- | --- | --- |
| `push` | Branch `main` | Build, publish, update Docker Hub description, scan |
| `push` | Tag matching `v*` | Build, publish (semver tags), scan |
| `pull_request` | Targeting `main` | Build only, validating both platforms; nothing is published |
| `schedule` | `0 2 * * 1` (Mondays 02:00 UTC) | Rebuild and republish to pick up base-image security updates and floating Node.js and pnpm patch releases |

### 5.2 Environment, permissions and secrets

| Name | Kind | Value / use |
| --- | --- | --- |
| `REGISTRY` | env | `docker.io` |
| `IMAGE_NAME` | env | `lvnacy/node-devcontainer` |
| `GHCR_REGISTRY` | env | `ghcr.io` |
| `GHCR_IMAGE_NAME` | env | `lvnacy-containers/node-devcontainer` (must be lowercase) |
| `DOCKERHUB_USERNAME` | secret | Docker Hub login and description update |
| `DOCKERHUB_TOKEN` | secret | Docker Hub login and description update |
| `GITHUB_TOKEN` | automatic | GHCR login; Trivy registry pull |
| `contents: read` | permission | Checkout |
| `packages: write` | permission | Push to GHCR |

### 5.3 Supply-chain conventions

- Every action is a fork under the `lvnacy-actions` organisation, referenced by **full commit SHA**, never by a tag or branch.
- Upgrading an action means syncing the fork, reviewing the diff, and replacing the SHA. Keep a trailing `# vX.Y.Z` comment on the line where the upstream version is useful (as on the Trivy step).
- When pinning from an annotated upstream tag, use the **commit** the tag points to (`git ls-remote --tags <repo>` lists it as the `^{}` entry), not the tag object's own SHA.

### 5.4 Job: `build-and-push`

Runs on `ubuntu-latest`. Steps run in this order. "Not PR" means `github.event_name != 'pull_request'`.

| # | Step | Condition | Purpose |
| --- | --- | --- | --- |
| 1 | Checkout repository | always | Fetch the source |
| 2 | Set up Docker Buildx | always | Provide the Buildx builder needed for multi-platform builds |
| 3 | Log in to Docker Hub | not PR | Authenticate to `docker.io` with the Docker Hub secrets |
| 4 | Log in to GitHub Container Registry | not PR | Authenticate to `ghcr.io` as `github.actor` with `GITHUB_TOKEN` |
| 5 | Extract metadata (`id: meta`) | always | Compute tags and OCI labels for both registries |
| 6 | Build and push Docker image (`id: build`) | always | Build for both platforms; push only when not PR |
| 7 | Update Docker Hub description | not PR **and** ref is `refs/heads/main` | Publish `.github/README.md` as the Docker Hub description |
| 8 | Scan image with Trivy | not PR | Vulnerability gate on the pushed image |

**Step 5, metadata.** Both registries are listed under `images`, so every tag in [5.5](#55-registries-and-tags) is applied to both. The OCI labels it produces (`org.opencontainers.image.*`, including `source` and `revision`) are attached in step 6; GHCR uses `source` to link the package to this repository.

**Step 6, build.** Context `.`, file `./Dockerfile`, platforms `linux/amd64,linux/arm64`. `push` is true only when not a PR, so pull requests still prove that both platforms build. Cache is read from and written to the GitHub Actions cache (`type=gha`, `mode=max`, which also caches intermediate stages). The step exposes the pushed manifest `digest`, which step 8 consumes. No build arguments are passed. The published manifest list carries the two runnable platforms plus attestation manifests (listed as `unknown/unknown`, one per platform) attached by the build. Verified on Docker Hub on 2026-11-08: `latest` lists both `linux/amd64` and `linux/arm64`.

**Step 7, description.** The README is the Docker Hub description, so it must read correctly outside GitHub: use absolute URLs, never relative links.

**Step 8, scan.**

| Setting | Value | Reason |
| --- | --- | --- |
| `image-ref` | `ghcr.io/lvnacy-containers/node-devcontainer@<digest>` | Scans exactly what was just pushed, not a moving tag |
| `scanners` | `vuln` | Vulnerabilities only; secret scanning is noisy on a dev image |
| `severity` | `CRITICAL,HIGH` | Gate threshold |
| `ignore-unfixed` | `true` | Do not fail on vulnerabilities with no available fix |
| `exit-code` | `1` | A finding fails the job |
| `TRIVY_USERNAME` / `TRIVY_PASSWORD` | `github.actor` / `GITHUB_TOKEN` | New GHCR packages start out private |

The scan runs **after** publication, so a failing scan marks the run failed but does not unpublish the tags. Trivy scans the image variant matching the runner (amd64).

### 5.5 Registries and tags

| Registry | Image |
| --- | --- |
| Docker Hub | `docker.io/lvnacy/node-devcontainer` |
| GitHub Container Registry | `ghcr.io/lvnacy-containers/node-devcontainer` |

| Rule | Example tag | Produced when |
| --- | --- | --- |
| `type=ref,event=branch` | `main` | Push to `main` |
| `type=ref,event=pr` | `pr-12` | Pull request (built, never pushed) |
| `type=semver,pattern={{version}}` | `2.0.0` | Push of a `v*` tag |
| `type=semver,pattern={{major}}.{{minor}}` | `2.0` | Push of a `v*` tag |
| `type=semver,pattern={{major}}` | `2` | Push of a `v*` tag |
| `type=raw,value=latest` | `latest` | Run on the default branch (pushes to `main` and scheduled runs) |
| `type=schedule,pattern=weekly-{{date 'YYYYMMDD'}}` | `weekly-20261109` | Scheduled run |

---

## 6. Runtime compatibility

| Runtime | Build | Run | Dev Containers extension | Notes |
| --- | --- | --- | --- | --- |
| Docker | `docker build` | `docker run` | Supported | Reference runtime; CI builds with Buildx. Build and run verified by the maintainer |
| Podman | `podman build` | `podman run` | Needs a Docker-compatible socket | Rootless: pass `--userns=keep-id:uid=1000,gid=1000` so `vscode` owns bind mounts. Podman and Buildah find `Dockerfile` automatically, so no `Containerfile` is needed |
| Apple `container` | `container build` | `container run` | Not supported: no Docker Engine API | Apple silicon; macOS 26 is the supported target, macOS 15 has limited networking. Run `container system start` once. Build and run verified by the maintainer |

Docker and Apple `container` have been verified by the maintainer (build and run); the full checklist in [8](#8-verification-checklist) has not been recorded for either. Podman is expected to work because the image is plain OCI, but it is **not yet verified**. Two behaviours differ between runtimes and are the most likely to need attention:

1. **Bind-mount ownership.** How host file ownership maps to UID 1000 inside the container varies by runtime. If `/workspace` is not writable, rebuild with `USER_UID` / `USER_GID` matching the host user, or use the runtime's user-namespace mapping.
2. **Named-volume ownership seeding.** [3.4.4](#344-pre-created-home-directories) relies on Docker's copy-up behaviour. Apple's named volumes are implemented differently (sparse filesystem images), and volume lifecycles differ from Docker's. Confirm a fresh volume mounted at the pnpm store is writable by UID 1000.

---

## 7. Derived images: per-project toolchains

**Status: documented, not yet verified.** This pattern is built from documented mise and Dev Containers behaviour, but it has not been built or run. [7.6](#76-unverified-assumptions-and-test-plan) lists what to test. Update this paragraph once it has been.

### 7.1 Purpose

The toolchain in the base image is fixed and read-only ([9](#9-known-limitations), item 1). A project that needs other Node.js or pnpm versions declares them in a `mise.toml` committed with the project, and builds a thin image `FROM` the published one. The base supplies the OS, the user, the hardening and mise. The derived image supplies only the versions that differ.

- The version declaration lives in the project, in a file that works anywhere mise runs: on the host, in CI, in a container, under any runtime.
- The derived Dockerfile is boilerplate. It does not change when the versions do.
- The base image's hardening is preserved: the new installs are root-owned and read-only for `vscode`.

A copy-ready example is in [`examples/derived-image/`](https://github.com/lvnacy-containers/node-devcontainer/tree/main/examples/derived-image).

### 7.2 Layout

```
my-project/
├── mise.toml
└── .devcontainer/
    ├── Dockerfile
    └── devcontainer.json
```

### 7.3 Files

**`mise.toml`**

```toml
[tools]
node = "22"
```

Any tool mise supports may be listed. Tools that are not listed fall back to the base image's global pins (Node.js 24, pnpm 12).

**`.devcontainer/Dockerfile`**

```dockerfile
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
```

| Instruction | Purpose |
| --- | --- |
| `ARG BASE_IMAGE=...` | The base to derive from. In real projects pin a version tag or digest: `latest` moves with every weekly rebuild |
| `ARG USERNAME=vscode` | Must match the `USERNAME` the base image was built with |
| `USER root` | The toolchain directory is root-owned, so installing into it needs root. The root account has no password and no login shell, which does not affect `USER root` during a build |
| `WORKDIR /tmp/toolchain` and `COPY mise.toml ./` | mise resolves versions from the config in the current directory, so the file is copied into a scratch directory and installed from there |
| `RUN mise trust && mise install` | Installs the versions in the copied file. The base image's `MISE_*` environment variables are inherited, so installs land in `/usr/local/share/mise` ([4.2](#42-environment-variables)) |
| `chown -R ... /usr/local/share/mise/cache` | The cache directory is the one location `vscode` must be able to write ([3.4.6](#346-the-mise-cache-exception)). An install run as root can leave root-owned files in it |
| `WORKDIR /workspace` and `USER $USERNAME` | Restores the base image's working directory and non-root user |

**`.devcontainer/devcontainer.json`**

```json
{
    "name": "My project",
    "build": {
        "dockerfile": "Dockerfile",
        "context": ".."
    },
    "remoteUser": "vscode"
}
```

- `build` replaces `image`; the two are alternatives.
- `"context": ".."` makes the project root the build context, so `COPY mise.toml` finds the file. Without it the context is `.devcontainer/`.
- `remoteUser` must name the user created by `USERNAME`. It also keeps UID remapping available on Linux ([3.4.3](#343-the-non-root-user)).

### 7.4 Building without Dev Containers

From the project root:

```bash
docker build -f .devcontainer/Dockerfile -t my-project-dev .
podman build -f .devcontainer/Dockerfile -t my-project-dev .
container build -f .devcontainer/Dockerfile -t my-project-dev .
```

Run the result as described in the README, using `my-project-dev` as the image name. This is the route for Apple's `container`, which the Dev Containers extension cannot drive ([6](#6-runtime-compatibility)).

### 7.5 Behaviour

1. **Build-time snapshot, runtime live file.** The `mise.toml` copied at build time decides what is installed. At runtime mise reads the live `mise.toml` from the mounted project. The two agree only until the file changes. After editing it, rebuild the image (`Dev Containers: Rebuild Container` in VS Code). A version that is in the live file but was not installed at build time fails when the tool is invoked, because tools cannot be installed at runtime ([9](#9-known-limitations)).
2. **Precedence.** The project's `mise.toml` overrides the base image's global pins for the same tool inside the project directory (mise's usual rule that closer configuration wins). Outside it, the global pins apply.
3. **Scope.** Only mise-managed tools are affected. TypeScript in the base image is a global npm package under `/usr/local`, not a mise tool; per-project TypeScript belongs in `node_modules` ([3.3.5](#335-typescript-7-and-the-toolchain-check)).
4. **Hardening.** Installed versions are root-owned and read-only for `vscode`.
5. **Base updates.** A derived image does not receive base-image updates, including the weekly security rebuild, until it is rebuilt against a freshly pulled base.
6. **Size.** The image grows by every version installed; the base image's own Node.js remains in it.
7. **Network.** The build needs network access to download the tools.

### 7.6 Unverified assumptions and test plan

| # | Assumption | How to check | If it fails |
| --- | --- | --- | --- |
| 1 | `mise install` in `/tmp/toolchain` installs into `/usr/local/share/mise`, because the base's `MISE_DATA_DIR` is inherited | After the build, `ls /usr/local/share/mise/installs/node` lists the new version | Set `MISE_DATA_DIR` explicitly in the derived Dockerfile |
| 2 | Shims resolve the project's version inside the project directory and the global one elsewhere | `node --version` in the project shows the `mise.toml` version; after `cd /` it shows v24.x | Inspect `mise ls` and `mise doctor` for config precedence |
| 3 | `mise trust` is needed (or harmless) at build time | The build succeeds; try removing `mise trust` and rebuild | Drop it if it is unnecessary |
| 4 | Trust decisions are per user. The build records trust for root, so `vscode` may need to trust the live `/workspace` config itself | As `vscode`, run `node --version` in the project directory and look for a trust error | Add `"postCreateCommand": "mise trust"` to `devcontainer.json`, or set `MISE_TRUSTED_CONFIG_PATHS` to the project path in the Dockerfile. Trusting a config lets its `[env]`, templates and scripts run, so do this only for projects you control |
| 5 | `vscode` can write the cache after a root-run install | `touch /usr/local/share/mise/cache/probe` succeeds and `mise ls` runs without errors, as `vscode` | Extend the `chown`, or point `MISE_CACHE_DIR` at a `vscode`-owned path |
| 6 | The new installs are read-only for `vscode` | `touch /usr/local/share/mise/installs/probe` is denied | Check which step created the files as `vscode` |
| 7 | `build.context` is resolved relative to `devcontainer.json`, so `".."` exposes `mise.toml` | `Dev Containers: Reopen in Container` builds without a `COPY` error | Adjust `context` or the `COPY` path |
| 8 | The same Dockerfile builds under all three runtimes with `-f .devcontainer/Dockerfile` | Run the three commands in [7.4](#74-building-without-dev-containers); check `container build --help` for the file flag | Adjust the flag per runtime |
| 9 | The rebuild flow behaves as described in [7.5](#75-behaviour) item 1 | Change the version in `mise.toml` without rebuilding and confirm the failure; rebuild and confirm it clears | Update item 1 to match what happens |

Record the results here and move the pattern out of "not yet verified" when the table passes.

---

## 8. Verification checklist

Run these inside a container started from a freshly built image on each supported runtime. Expected results are in the comments.

```bash
id                                        # uid=1000(vscode) gid=1000(vscode)
node --version                            # v24.x
pnpm --version                            # 12.x
tsc --version                             # 7.x
mise --version                            # matches MISE_VERSION
command -v apt-get dpkg                   # no output
test -e /var/lib/apt && echo present      # no output
su -                                      # authentication fails: root is locked
touch /usr/local/share/mise/config.toml   # Permission denied
touch /usr/local/share/mise/cache/probe   # succeeds
touch ~/.local/share/pnpm/store/probe     # succeeds
```

With the project bind-mounted at `/workspace`:

```bash
touch /workspace/probe && rm /workspace/probe   # succeeds
```

With a fresh named volume mounted at `/home/vscode/.local/share/pnpm/store`:

```bash
touch ~/.local/share/pnpm/store/probe           # succeeds
touch ~/.local/state/mise/probe                 # succeeds (parents not root-owned)
```

Registry-level checks, after a publish:

```bash
docker buildx imagetools inspect ghcr.io/lvnacy-containers/node-devcontainer:latest
# lists linux/amd64 and linux/arm64, plus two unknown/unknown entries:
# attestation manifests (one per platform), which are not runnable platforms
```

A vulnerability scan of the image should still list Debian packages, confirming the dpkg database is intact.

---

## 9. Known limitations

1. **No runtime toolchain changes.** `mise install`, `mise use` for versions that are not already installed, and `npm install -g` cannot write to the read-only toolchain. Use per-project dependencies, `pnpm add -g` (which writes to `PNPM_HOME`), or build a derived image with the versions you need ([7](#7-derived-images-per-project-toolchains)), or a variant of this image with different pins.
2. **Dev Containers needs the Docker Engine API.** Apple's `container` does not provide it, so the extension cannot drive it directly. Third-party bridges exist but are independent projects and not endorsed here.
3. **Volume and bind-mount ownership differ across runtimes** ([6](#6-runtime-compatibility)).
4. **Version pinning is by major.** Node.js and pnpm patch/minor versions and TypeScript `^7` float at build time; builds are not bit-for-bit reproducible across dates.
5. **Documentation files are removed.** The cleanup deletes `/usr/share/doc/*`, which includes the per-package copyright files Debian ships there. Confirm this is acceptable for how the image is redistributed.
6. **Scan scope.** Trivy scans only the amd64 variant, and only after publication.
7. **No concurrency control.** The workflow defines no `concurrency` group, so a scheduled run and a push can overlap and race on `latest`.
8. **GHCR visibility.** A newly created GHCR package is private until its visibility is changed in the package settings.

---

## 10. Maintenance

### 10.1 Changing the Dockerfile or workflow

Update this document in the same commit, add a `CHANGELOG.md` entry, and keep the Dockerfile free of commentary ([3.1](#31-authoring-rules)). If the derived-image pattern changes, keep section 7 and `examples/derived-image/` in step.

### 10.2 Bumping pins

| Pin | Where | Procedure |
| --- | --- | --- |
| mise | `ARG MISE_VERSION` | Change the value, rebuild, run the checklist |
| Node.js, pnpm | `mise use --global node@N pnpm@N` | Change the major; this is a breaking change if the major moves ([10.4](#104-versioning)) |
| TypeScript | `typescript@^N` | Change the range; update the notes in [3.3.5](#335-typescript-7-and-the-toolchain-check) |
| Base image | `ARG BASE_IMAGE` | Change the default; run the checklist |
| Actions | `uses:` SHAs in the workflow | Sync the fork, review, replace the SHA ([5.3](#53-supply-chain-conventions)) |

### 10.3 Releasing

Merge to `main`, then push a `vX.Y.Z` tag. The tag run publishes the semver tags in [5.5](#55-registries-and-tags) to both registries.

### 10.4 Versioning

The project follows Semantic Versioning, where the interface is the [image contract](#2-image-contract) and the tables in [4](#4-reference-tables).

- **Major:** changes to the user name or default UID/GID, working directory, filesystem layout, environment variables, removal of an included tool, or a new major version of Node.js, pnpm or TypeScript.
- **Minor:** new tools, build arguments or registries.
- **Patch:** security updates, bug fixes, documentation.