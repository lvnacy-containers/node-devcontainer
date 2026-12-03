# Node.js Dev Container

A hardened Node.js development image with Node 24, pnpm 12 and TypeScript 7 managed by mise, running as a non-root user. It is a plain OCI image for `linux/amd64` and `linux/arm64`: it works with Docker, Podman and Apple's `container`, and is built for VS Code Dev Containers.

## Image

| Registry | Image |
| --- | --- |
| Docker Hub | `docker.io/lvnacy/node-devcontainer` |
| GitHub Container Registry | `ghcr.io/lvnacy-containers/node-devcontainer` |

Tags: `latest`, semantic versions (`2.0.0`, `2.0`, `2`) and weekly rebuilds (`weekly-YYYYMMDD`).

## Quick start

### VS Code Dev Containers

Install [VS Code](https://code.visualstudio.com/), the [Dev Containers extension](https://marketplace.visualstudio.com/items?itemName=ms-vscode-remote.remote-containers) and a Docker-compatible runtime. Create `.devcontainer/devcontainer.json` in your project:

```json
{
    "name": "Node.js Dev Container",
    "image": "lvnacy/node-devcontainer:latest",
    "remoteUser": "vscode",
    "customizations": {
        "vscode": {
            "extensions": [
                "ms-vscode.vscode-typescript-next",
                "dbaeumer.vscode-eslint"
            ]
        }
    }
}
```

Then run `Dev Containers: Reopen in Container` from the Command Palette.

> [!note]
> Remove `node_modules` before booting into the container, then run `pnpm install` inside it. A host-installed `node_modules` can conflict with the `pnpm` store. So long as the lockfile is current, dependency resolution is unaffected.

### Run directly

From your project directory:

```bash
# Docker
docker run -it --rm -v "$(pwd)":/workspace lvnacy/node-devcontainer:latest

# Podman (rootless)
podman run -it --rm --userns=keep-id:uid=1000,gid=1000 \
    -v "$(pwd)":/workspace docker.io/lvnacy/node-devcontainer:latest

# Apple container (Apple silicon)
container system start   # first run only
container run -it --rm -v "$(pwd)":/workspace docker.io/lvnacy/node-devcontainer:latest
```

The Dev Containers extension needs the Docker Engine API, which Apple's `container` does not provide. Use the commands above there.

### Build locally

```bash
docker build -t node-devcontainer .
podman build -t node-devcontainer .
container build -t node-devcontainer .
```

To match your host user, add `--build-arg USER_UID=$(id -u) --build-arg USER_GID=$(id -g)`. All build arguments are listed in the [specification](https://github.com/lvnacy-containers/node-devcontainer/blob/main/.github/SPEC.md#41-build-arguments).

## Per-project toolchains

The toolchain in this image is fixed and read-only. To use different Node.js or pnpm versions in a project, declare them in a `mise.toml` and build a thin derived image from this one. See the [example](https://github.com/lvnacy-containers/node-devcontainer/tree/main/examples/derived-image) and the [specification](https://github.com/lvnacy-containers/node-devcontainer/blob/main/.github/SPEC.md#7-derived-images-per-project-toolchains). This pattern is documented but not yet verified.

## Documentation

- [Specification](https://github.com/lvnacy-containers/node-devcontainer/blob/main/.github/SPEC.md): image contract, Dockerfile design and rationale, CI workflow, runtime compatibility, derived images, verification checklist and known limitations
- [Changelog](https://github.com/lvnacy-containers/node-devcontainer/blob/main/.github/CHANGELOG.md)

## License

MIT License. See [LICENSE](https://github.com/lvnacy-containers/node-devcontainer/blob/main/.github/LICENSE).

## Contributing

This project is not accepting PRs at this time. If you encounter a bug or have a suggestion to improve the image, please open an issue.