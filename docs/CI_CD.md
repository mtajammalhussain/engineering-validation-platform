# CI/CD Pipeline — Engineering Validation Platform

## 1. Overview

The Engineering Validation Platform (EVP) uses GitHub Actions to automate application testing, Docker image builds, publishing to GitHub Container Registry (GHCR), and deployment to a local Kubernetes development environment.

The workflow is defined in:

`.github/workflows/ci-cd.yml`

The pipeline supports three application services:

- Results API
- Reporting API
- Simulator

## 2. CI/CD Architecture

The pipeline follows this sequence:

```text
GitHub Push / Pull Request
          |
          v
Automated Unit Tests
          |
          v
Multi-platform Docker Builds
          |
          v
Push Images to GHCR (dev/main pushes only)
          |
          v
Deploy to Kubernetes (dev pushes only)
          |
          v
Verify Kubernetes Rollouts
```

## 3. Workflow Triggers

The GitHub Actions workflow supports:

- Pushes to `dev` and `main`.
- Pull Requests targeting `dev` and `main`.
- Manual execution through `workflow_dispatch`.

Pull Request executions run unit tests and Docker builds without publishing or deploying application images.

Pushes to `dev` trigger the complete CI/CD process, including automated Kubernetes development deployment.

Pushes to `main` publish Docker images but do not trigger the development deployment job.

## 4. Automated Testing

GitHub Actions uses Python 3.12 and pytest.

A matrix strategy executes the unit tests independently for:

| Service | Locally verified unit tests |
|---|---:|
| Results API | 441 |
| Reporting API | 394 |
| Simulator | 375 |
| **Total** | **1,210** |

All 1,210 unit tests passed during local verification on December 14, 2026.

The three corresponding GitHub Actions testing jobs also completed successfully.

## 5. Docker Image Builds

The workflow uses Docker Buildx and QEMU to build images for:

- `linux/amd64`
- `linux/arm64`

Docker builds execute only after all unit-test jobs succeed.

The existing Dockerfiles are reused from the individual service directories.

## 6. GitHub Container Registry

Docker images are published to private GHCR packages:

- `ghcr.io/mtajammalhussain/evp-results-api`
- `ghcr.io/mtajammalhussain/evp-reporting-api`
- `ghcr.io/mtajammalhussain/evp-simulator`

Each image is tagged with the Git commit SHA for traceability.

GitHub Actions authenticates to GHCR using `GITHUB_TOKEN` with package-write permissions.

Images are published only for qualifying branch-push workflow executions.

## 7. Automated Kubernetes Deployment

The development deployment uses:

- Self-hosted macOS ARM64 GitHub Actions runner: `evp-mac-deploy`
- Custom runner label: `evp-deploy`
- Kubernetes cluster context: `k3d-evp`
- Kubernetes namespace: `evp-dev`

The deployment job runs only after a successful push to `dev` and successful completion of all Docker build-and-publish jobs.

It performs the following operations:

1. Verifies the Kubernetes context and namespace.
2. Verifies that the GHCR image-pull Secret exists.
3. Applies the Results API and Reporting API Deployment manifests.
4. Updates the two APIs to their commit-tagged GHCR images.
5. Checks both Deployment rollouts.

The deployment does not recreate PostgreSQL, delete persistent storage, or automatically rerun the Simulator Job.

## 8. Security and Limitations

- Application credentials are stored in Kubernetes Secrets rather than committed to Git.
- Private GHCR images are pulled using the Kubernetes Secret `ghcr-pull-secret`.
- GHCR publishing uses GitHub Actions token permissions.
- The deployment job is restricted to `dev` branch push events.
- Pull Request jobs use GitHub-hosted runners and do not deploy.
- The self-hosted runner executes with access to the local Mac environment, so repository access and workflow changes must remain trusted.
- The local deployment depends on the Mac, Docker Desktop, k3d cluster, and runner being available.
- The registry-read token must be renewed or replaced when it expires.

This is a local development and demonstration architecture, not a production-ready hosting environment.

## 9. Successful Pipeline Verification

The full CI/CD pipeline completed successfully on December 16, 2026, following the merge of Pull Request #12 into `dev`.

**Deployment commit:**

`63264c6ba4d7cafa43c69ec3dfea2cb699441d1d`

Verification results:

- Three GitHub Actions unit-testing jobs passed.
- Three Docker build-and-publish jobs passed.
- The self-hosted Kubernetes deployment job passed.
- PostgreSQL Deployment: `1/1 Ready`.
- Results API Deployment: `1/1 Ready`.
- Reporting API Deployment: `1/1 Ready`.
- Both API Deployments reference GHCR images tagged with the deployment commit SHA.

## 10. References

- GitHub Actions workflow: `.github/workflows/ci-cd.yml`
- Kubernetes manifests: `k8s/dev/`
- Testing documentation: `docs/TESTING.md`
- Kubernetes documentation: `docs/KUBERNETES.md`
