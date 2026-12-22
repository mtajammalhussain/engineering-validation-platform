
# CI/CD Pipeline — Engineering Validation Platform

## 1. Overview

The Engineering Validation Platform (EVP) uses GitHub Actions to automate application testing, Docker image builds, publishing to GitHub Container Registry (GHCR), and deployment to a Kubernetes development environment hosted on Proxmox.

The workflow is defined in:

`.github/workflows/ci-cd.yml`

The pipeline supports three application services:

- Results API
- Reporting API
- Simulator

All CI/CD jobs execute on GitHub-hosted Ubuntu runners.

## 2. CI/CD Architecture

```mermaid
flowchart TD
    A[GitHub Push or Pull Request] --> B[Automated Unit Tests]
    B --> C[Multi-platform Docker Builds]
    C --> D{Branch Push?}
    D -->|No| E[CI Validation Complete]
    D -->|Yes| F[Publish Images to GHCR]
    F --> G{Dev Branch?}
    G -->|No| H[Images Published]
    G -->|Yes| I[Connect via Tailscale]
    I --> J[Restricted SSH Deployment]
    J --> K[Proxmox K3s Cluster]
    K --> L[Verify Kubernetes Rollouts]
```

## 3. Workflow Triggers

The GitHub Actions workflow supports:

| Event | Unit tests | Docker build | Publish images | Deploy |
|---|---|---|---|---|
| Pull request to dev or main | Yes | Yes | No | No |
| Push to dev | Yes | Yes | Yes | Yes |
| Push to main | Yes | Yes | Yes | No |
| Manual workflow dispatch | Yes | Yes | No | No |

Pull requests validate application changes before integration without publishing images or accessing deployment credentials.

Pushes to `dev` trigger the complete CI/CD process, including automated Kubernetes development deployment.

Automated production deployment is outside the current project scope.

## 4. Automated Testing

GitHub Actions uses Python 3.12 and pytest.

A matrix strategy executes the unit tests independently for each application service.

| Service | Locally verified unit tests |
|---|---:|
| Results API | 441 |
| Reporting API | 394 |
| Simulator | 375 |
| **Total** | **1,210** |

All 1,210 unit tests passed during local verification on December 14, 2026.

The corresponding GitHub Actions testing jobs also completed successfully.

Docker image builds depend on the successful completion of all unit-testing jobs.

## 5. Docker Image Builds

The workflow uses Docker Buildx and QEMU to build images for:

- `linux/amd64`
- `linux/arm64`

This supports both the ARM64-based local MacBook development environment and the AMD64-based Proxmox environment.

The existing Dockerfiles are reused from the individual service directories.

Each service is built independently using a matrix strategy.

## 6. GitHub Container Registry

Docker images are published to GitHub Container Registry:

- `ghcr.io/mtajammalhussain/evp-results-api`
- `ghcr.io/mtajammalhussain/evp-reporting-api`
- `ghcr.io/mtajammalhussain/evp-simulator`

Each image is tagged with the Git commit SHA to provide traceability between source code, container images and deployments.

GitHub Actions authenticates to GHCR using `GITHUB_TOKEN` with package-write permissions.

Images are published only for qualifying branch-push workflow executions.

The container packages use private registry access independently of the public GitHub repository.

## 7. Automated Kubernetes Deployment

### 7.1 Deployment environment

| Component | Configuration |
|---|---|
| CI/CD runner | GitHub-hosted Ubuntu |
| Infrastructure | Proxmox virtual machine |
| Operating system | Ubuntu 24.04 LTS |
| Kubernetes distribution | K3s |
| Kubernetes namespace | evp-dev |
| Network connectivity | Tailscale |
| Remote deployment | Restricted SSH |
| Deployment identity | evpdeploy |

The original self-hosted macOS deployment runner was replaced by a GitHub-hosted runner to remove the dependency on the local MacBook.

### 7.2 Deployment process

The deployment job executes only after a successful push to `dev` and successful completion of all Docker build-and-publish jobs.

It performs the following operations:

1. Establishes private network connectivity through Tailscale.
2. Configures SSH authentication using a dedicated deployment key.
3. Verifies the remote SSH host against the pinned host key.
4. Connects to the Proxmox virtual machine.
5. Executes the authorised deployment command with the Git commit SHA.
6. Updates the Results API and Reporting API container images.
7. Waits for both Kubernetes Deployment rollouts to complete.

The deployment does not recreate PostgreSQL, delete persistent storage, automatically execute database migrations or rerun the Simulator Job.

### 7.3 Deployment scope

The CI/CD deployment updates existing application Deployments.

The initial Kubernetes environment, database configuration, Secrets, persistent storage, migration jobs and monitoring infrastructure are provisioned separately.

## 8. Security

### 8.1 GitHub Actions permissions

The workflow defines read-only repository access by default:

```yaml
permissions:
  contents: read
```

The Docker build job explicitly requests the additional permission required to publish container images:

```yaml
permissions:
  contents: read
  packages: write
```

This follows the principle of least privilege.

### 8.2 GitHub Actions Secrets

| Secret | Purpose |
|---|---|
| TS_OAUTH_CLIENT_ID | Tailscale OAuth client identification |
| TS_OAUTH_SECRET | Tailscale OAuth authentication |
| EVP_DEPLOY_SSH_KEY | Dedicated SSH deployment private key |

Deployment secrets are referenced by the deployment job, which is restricted to push events on the `dev` branch.

Secret values are not stored in the repository.

### 8.3 Private network connectivity

Tailscale provides private network connectivity between the GitHub-hosted runner and the Proxmox virtual machine.

The CI/CD identity uses the tag `tag:evp-ci`.

The configured Tailscale access policy restricts this identity to SSH access to the intended deployment server.

### 8.4 SSH hardening

The remote deployment uses:

- Dedicated `evpdeploy` Linux user.
- Public-key authentication.
- Strict SSH host-key verification.
- A forced SSH command that restricts the deployment interface.
- Validation of the supplied 40-character Git commit SHA.
- Restricted sudo permissions for the authorised deployment script.

The pinned public SSH host key is stored in:

`.github/evp_proxmox_known_hosts`

The server-side scripts are:

- `/usr/local/sbin/evp-ci-ssh`
- `/usr/local/sbin/evp-ci-rollout`

Both scripts are managed on the deployment server. Their installation is a separate infrastructure setup requirement.

### 8.5 Kubernetes RBAC

A dedicated Kubernetes ServiceAccount, Role and RoleBinding restrict the intended CI/CD deployment permissions within the `evp-dev` namespace.

The deployment identity can inspect the required Kubernetes resources and patch the two application Deployments:

- `results-api`
- `reporting-api`

It is not authorised to delete Deployments.

The server-side deployment script further restricts operations to updating application images and verifying rollouts.

### 8.6 Application and registry credentials

Application credentials are stored in Kubernetes Secrets.

Private GHCR images are pulled using the Kubernetes Secret `ghcr-pull-secret`.

Example configuration files contain placeholder values rather than operational credentials.

### 8.7 Repository protection

The public GitHub repository uses a branch protection ruleset for the `dev` branch.

Changes are integrated through pull requests with required CI status checks.

Force pushes and branch deletion are restricted.

Git history was reviewed using Gitleaks before public release. The three reported findings were inspected and confirmed to be synthetic test data.

## 9. Successful Pipeline Verification

### 9.1 Initial local deployment

The initial CI/CD implementation was verified using the self-hosted macOS runner and a local k3d Kubernetes cluster.

This established the application build, registry publishing and automated Kubernetes deployment process.

### 9.2 Proxmox deployment

Automated deployment to Proxmox was successfully verified following the merge of Pull Request #14 into `dev`.

Deployment commit:

`9280bc0699a5f644d4e7fbfbadddfc7487aba824`

Verification results:

- Three GitHub Actions unit-testing jobs passed.
- Three Docker build-and-publish jobs passed.
- Automated Proxmox deployment job passed.
- PostgreSQL Deployment: 1/1 Ready.
- Results API Deployment: 1/1 Ready.
- Reporting API Deployment: 1/1 Ready.
- Both API Deployments referenced GHCR images tagged with the deployment commit SHA.

A subsequent workflow run following Pull Request #15 also completed successfully after the default GitHub Actions permissions were restricted.

### 9.3 Deployment verification commands

The following commands can be executed on the Proxmox virtual machine to inspect the running application:

```bash
sudo k3s kubectl get deployments -n evp-dev
```

```bash
sudo k3s kubectl get pods -n evp-dev
```

```bash
sudo k3s kubectl get deployments -n evp-dev \
  -o custom-columns='NAME:.metadata.name,IMAGE:.spec.template.spec.containers[0].image,READY:.status.readyReplicas'
```

The deployed application image tags can be compared with the commit SHA shown in the corresponding GitHub Actions workflow run.

## 10. Current Limitations and Future Improvements

- The deployment environment uses a single-node K3s cluster.
- PostgreSQL and persistent storage are not highly available.
- Initial environment provisioning is separate from application CI/CD.
- Database migrations are not automatically executed by the deployment pipeline.
- Server-side deployment configuration is not yet fully version-controlled.
- Automated vulnerability scanning is not currently integrated into the pipeline.
- A controlled production deployment and approval process could be introduced.
- Registry and deployment credentials require periodic review and rotation.
- Automated backup, restore and rollback verification remain future improvements.

The current implementation is intended as a DevOps development and demonstration environment rather than a production-ready hosting platform.

## 11. References

- [GitHub Actions workflow](../.github/workflows/ci-cd.yml)
- [Kubernetes manifests](../k8s/dev/)
- [Testing documentation](TESTING.md)
- [Kubernetes documentation](KUBERNETES.md)
- [Project README](../README.md)
