# Derived image example

A per-project toolchain on top of `node-devcontainer`. The project declares its versions in `mise.toml`; a small Dockerfile builds on the published image and installs them.

> [!warning]
> This pattern is documented but **not yet verified**. See the [specification](https://github.com/lvnacy-containers/node-devcontainer/blob/main/.github/SPEC.md#7-derived-images-per-project-toolchains) for how it works and a test plan.

## Files

```
mise.toml                          # the versions this project uses (here: Node 22)
.devcontainer/
├── Dockerfile                     # derives from node-devcontainer and installs mise.toml
└── devcontainer.json              # builds that Dockerfile with the project root as context
```

## Use it in a project

1. Copy `.devcontainer/` into the root of your project, next to your own `mise.toml`.
2. In `.devcontainer/Dockerfile`, replace `latest` in `BASE_IMAGE` with a version tag so rebuilds are reproducible.
3. In VS Code, run `Dev Containers: Reopen in Container`.
4. After you change `mise.toml`, run `Dev Containers: Rebuild Container`. The versions are installed at build time, so an edited file is not picked up until you rebuild.

## Use it without Dev Containers

From the project root (the directory containing `mise.toml`):

```bash
docker build -f .devcontainer/Dockerfile -t my-project-dev .
podman build -f .devcontainer/Dockerfile -t my-project-dev .
container build -f .devcontainer/Dockerfile -t my-project-dev .
```

Then run it the same way as the base image, using `my-project-dev` as the image name.

## Check that it worked

Inside the container, from your project directory (`/workspaces/<project>` in Dev Containers, `/workspace` with the `run` commands):

```bash
node --version                    # v22.x: the version from mise.toml
cd / && node --version            # v24.x: the base image's global version
```