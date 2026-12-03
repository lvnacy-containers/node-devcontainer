# Changelog

All notable changes to this project will be documented in this file.

The format is based on [Keep a Changelog](https://keepachangelog.com/en/1.0.0/),
and this project adheres to [Semantic Versioning](https://semver.org/spec/v2.0.0.html).

## [Unreleased]

### Added
- `.github/SPEC.md`: specification of the image contract, the Dockerfile and its rationale, the CI workflow, runtime compatibility, a verification checklist and known limitations
- Derived-image pattern for per-project toolchains: specification section 7 and an example in `examples/derived-image/` (documented, not yet verified)
- Images are also published to GitHub Container Registry (`ghcr.io/lvnacy-containers/node-devcontainer`) alongside Docker Hub
- `BASE_IMAGE` build argument for building from a mirror or an alternative registry
- README sections for running the image with Podman and Apple's `container`

### Changed
- Base images are fully qualified (`docker.io/library/debian:13-slim`) so every OCI runtime resolves them identically
- Dockerfile commentary moved into `.github/SPEC.md`; the Dockerfile keeps a single header comment pointing to it
- README slimmed to quick-start material, with absolute links to the specification (it doubles as the Docker Hub description, where relative links break)
- Removed the `# syntax=docker/dockerfile:1` directive; no BuildKit-only features are used
- Security scan switched from Docker Scout to Trivy (`lvnacy-actions/trivy-action`, fork of `aquasecurity/trivy-action` pinned to v0.36.0). It scans the pushed image by digest and ignores vulnerabilities with no available fix
- README documents that the toolchain baked into the image is read-only, and no longer assumes Docker specifically

### Fixed
- Runtime-stage cleanup used brace expansion, which `/bin/sh` (dash) does not perform, so `/var/lib/apt` was never removed
- Removed unused `BUILDTIME`, `VERSION` and `REVISION` build arguments from the workflow (OCI labels already come from the metadata action)
- Corrected a comment claiming `dpkg -l` still works after the dpkg binaries are removed

## [2.0.0] - 2026-09-15

### Added
- Dual remote repository system for private development and public distribution
- PR-based sync workflow with timestamped branches (sync/public-YYYYMMDD-HHMMSS)
- GitHub Actions workflow for automated Docker Hub publishing
- Multi-platform container builds (AMD64 + ARM64)
- Docker Scout security scanning with vulnerability reporting
- Weekly scheduled rebuilds for security updates
- Comprehensive sync automation with .warp/sync-public.sh
- Interactive repository setup with .warp/setup-remotes.sh
- Conversation archive system in .warp directory
- Context preservation for AI-assisted development sessions

### Changed
- GitHub Actions configured for lvnacy/node-devcontainer Docker Hub repository
- .github directory structure maintained in both private and public repositories
- Workflows directory (.github/workflows) exclusively for public repository CI/CD
- Sync system creates PR-ready branches instead of direct main branch pushes

### Infrastructure
- Initial Node.js Dev Container implementation
- Multi-stage Dockerfile with builder and runtime stages
- Mise integration for Node.js version management
- VS Code Dev Container optimization with `vscode` user convention
- Security hardening with non-root execution
- Global TypeScript installation
- Comprehensive README with usage examples
- MIT license for open source distribution

### Features
- **Mise Integration**: Seamless Node.js version management
- **VS Code Optimized**: Pre-configured for Dev Container extension
- **Security First**: Non-root execution with hardened runtime
- **TypeScript Ready**: Global TypeScript installation
- **Multi-Stage Build**: Optimized for development and production

### Security
- Root account completely disabled (no password, nologin shell)
- Minimal attack surface with cleaned package managers
- Non-privileged user execution
- Optimized layer caching for faster rebuilds

## [1.0.0] - 2024-09-30

### Added
- Initial release of Node.js Dev Container
- Dockerfile with multi-stage build architecture
- Volta-based Node.js version management
- VS Code Dev Container integration
- Security-hardened runtime environment
- TypeScript development support

### Changed
- N/A (Initial release)

### Deprecated
- N/A (Initial release)

### Removed
- N/A (Initial release)

### Fixed
- N/A (Initial release)

### Security
- Implemented non-root user execution
- Disabled root account access
- Minimized container attack surface

---

## Version Guidelines

### Version Types
- **Major (X.0.0)**: Breaking changes to the container interface or requirements
- **Minor (X.Y.0)**: New features, tools, or significant improvements
- **Patch (X.Y.Z)**: Bug fixes, security updates, or minor improvements

### Change Categories
- **Added**: New features, tools, or capabilities
- **Changed**: Changes to existing functionality
- **Deprecated**: Features marked for removal in future versions
- **Removed**: Features removed in this version
- **Fixed**: Bug fixes and corrections
- **Security**: Security-related changes and updates