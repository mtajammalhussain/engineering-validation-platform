# Security and DevSecOps — Engineering Validation Platform

## 1. Overview

The Engineering Validation Platform (EVP) implements security controls
across the application, PostgreSQL, container images, GitHub Actions,
and the Proxmox K3s deployment environment.

The project demonstrates practical DevSecOps principles in a
development and portfolio environment.

These controls do not establish production-grade security or
constitute a formal security assessment.

## 2. Security Architecture

```text
Developer
   |
   v
GitHub repository
   |
   | Pull Request / protected dev branch
   v
GitHub Actions
   |
   +--> Unit tests
   |
   +--> Docker image builds
   |       |
   |       v
   |      GHCR
   |
   +--> dev deployment
           |
           | Tailscale private network
           v
       SSH authentication
           |
           | Restricted deployment account
           v
       Kubernetes RBAC
           |
           v
       Proxmox K3s
           |
           +--> Results API
           +--> Reporting API
           +--> PostgreSQL
```

## 3. Source Control Security

The GitHub repository uses a protected `dev` branch.

The configured branch ruleset requires changes to go through
Pull Requests and prevents force pushes and branch deletion.

Required CI checks help prevent untested changes from being merged.

The ruleset does not require an approving code review.

The repository does not treat the `main` branch as an automatically
deployed production environment.

## 4. GitHub Actions Security

Workflow:

`.github/workflows/ci-cd.yml`

### 4.1 Restricted permissions

The workflow declares:

```yaml
permissions:
  contents: read
```

This provides read-only repository access by default.

The Docker build job requests:

```yaml
permissions:
  contents: read
  packages: write
```

Package-write access is required for publishing images to GitHub
Container Registry.

This permission is defined for the build job, including its
Pull Request runs. However, registry login and image publishing
are conditional on a push event.

### 4.2 Automated checks

The workflow runs unit tests for three services:

- Results API
- Reporting API
- Simulator

Docker builds depend on successful unit tests.

Pull Requests run the test and build stages without publishing
container images.

### 4.3 Deployment restrictions

The automated deployment job runs only when:

- The event is a push.
- The target branch is `dev`.
- All required upstream workflow jobs have succeeded.

The `main` branch can build and publish images but does not trigger
the Proxmox development deployment.

### 4.4 Secrets management

The workflow uses these GitHub Actions Secrets:

- `TS_OAUTH_CLIENT_ID`
- `TS_OAUTH_SECRET`
- `EVP_DEPLOY_SSH_KEY`

The deployment SSH key is written to a temporary file with
restrictive permissions.

The workflow uses `umask 077` and `chmod 600` to prevent other
runner users from accessing the private key file.

The private key is validated before attempting deployment.

Secrets must not be stored in tracked repository files.

## 5. Private Deployment Network

The deployment runner connects to the Proxmox environment
through Tailscale.

The workflow uses:

`tailscale/github-action@v4`

The CI runner joins the private network using a scoped
OAuth client and the `tag:evp-ci` identity.

The Proxmox deployment is reached through its private
Tailscale address rather than a publicly exposed application
deployment endpoint.

Tailscale provides a private transport path. It does not replace
SSH authentication or Kubernetes authorisation.

## 6. SSH Deployment Security

The workflow authenticates using a dedicated SSH private key.

Relevant SSH settings include:

```text
IdentitiesOnly=yes
BatchMode=yes
StrictHostKeyChecking=yes
ConnectTimeout=15
```

A repository-maintained known-hosts file is used:

`.github/evp_proxmox_known_hosts`

This prevents the workflow from silently accepting an unknown
SSH host key.

The deployment account is:

`evpdeploy`

The Proxmox host was configured to restrict this account to
a controlled deployment command.

The workflow invokes:

`deploy <commit-sha>`

The deployment account is not intended to provide a general
interactive administration shell to GitHub Actions.

SSH host restrictions and deployment account configuration
must be maintained on the Proxmox virtual machine.

## 7. Kubernetes Deployment Authorisation

The automated deployment uses restricted Kubernetes RBAC.

The dedicated Kubernetes deployment identity is:

`evp-ci-deployer`

Its permissions were configured to update only the required
application Deployments in the `evp-dev` namespace.

The CI/CD deployment updates:

- Results API Deployment
- Reporting API Deployment

The deployment identity is not intended to administer the
entire Kubernetes cluster, modify database storage, or manage
monitoring resources.

This restricts the impact of a compromised deployment credential,
although it does not eliminate all risks.

## 8. Container Registry and Image Security

Container images are stored in GitHub Container Registry:

- `ghcr.io/mtajammalhussain/evp-results-api`
- `ghcr.io/mtajammalhussain/evp-reporting-api`
- `ghcr.io/mtajammalhussain/evp-simulator`

Images are tagged using the complete Git commit SHA.

This connects each deployment to a specific source commit.

SHA-based image tags improve traceability but are not the same
as cryptographically pinned image digests.

Kubernetes uses a registry authentication Secret to pull
private application images where required.

Registry tokens must not be committed to Git.

## 9. Application Security

### 9.1 Results API authentication

The Results API requires an API key for result submission.

The API key is supplied through the `X-API-Key` HTTP header.

In Kubernetes, the credential is obtained from the Secret:

`evp-results-api-key`

The API validates submitted data through its FastAPI/Pydantic
request models.

Authentication and request validation are separate controls:
both are required for accepting a result.

### 9.2 Database least privilege

PostgreSQL uses separate application identities:

| Role | Purpose |
|---|---|
| `evp_writer` | Database writes required by the Results API |
| `evp_reader` | Read-only access for the Reporting API |

The Reporting API uses the read-only database role instead of
the PostgreSQL administrative account.

Database passwords are supplied through Kubernetes Secrets.

### 9.3 Kubernetes application configuration

Implemented controls include:

- Internal ClusterIP Services.
- Kubernetes Secrets for application credentials.
- Separate application and monitoring namespaces.
- Non-root API application containers.
- Liveness and readiness probes.
- CPU and memory resource limits on long-running Deployments.

Kubernetes Secrets should not be confused with proof of
encryption at rest or a complete secret-management solution.

## 10. Security Scanning

### 10.1 Gitleaks

Gitleaks was used manually to inspect repository history
for potential secrets.

Reported findings were reviewed against the relevant source
files. The findings investigated during the project were
identified as test values rather than actual production
credentials.

These manual checks do not prove that the entire repository
will remain free of secrets.

Gitleaks is not currently an enforced step in the GitHub
Actions workflow.

### 10.2 Trivy

Trivy was used manually to examine container-image
vulnerabilities.

The Results API image was inspected and changes were made
to reduce the previously identified vulnerabilities.

The earlier scan still reported HIGH-severity findings.
Therefore, the image must not be described as vulnerability-free.

The scan results reflect the images and vulnerability
database available at the time of testing.

The current workflow does not automatically execute Trivy
or block deployment based on vulnerability thresholds.

### 10.3 Dependency scanning

The workflow installs Python dependencies and executes tests,
but it does not include an enforced dependency vulnerability
scan.

Automated dependency scanning remains an improvement area.

## 11. Remaining Risks and Limitations

The following measures have not been established as completed:

- Automated Trivy scanning in CI/CD.
- Automated Gitleaks scanning in CI/CD.
- Enforced dependency vulnerability scanning.
- Container image signing and signature verification.
- Image deployment pinned to immutable digests.
- Comprehensive Kubernetes NetworkPolicies.
- Public-facing HTTPS/TLS and Ingress hardening.
- Verified secret encryption-at-rest configuration.
- Multi-node Kubernetes high availability.
- Independently verified database backup and restore.
- Formal penetration testing or production security audit.

GitHub Actions dependencies are referenced by version tags rather
than pinned full commit SHAs.

The project should therefore be described as a working
development deployment with implemented security measures,
not a production-hardened platform.

## 12. Recommended Improvements

Recommended future work:

1. Add automated Gitleaks scanning to Pull Request checks.
2. Add Trivy image scanning with a documented severity policy.
3. Add dependency scanning and remediation procedures.
4. Pin GitHub Actions to reviewed commit SHAs.
5. Introduce container image signatures or digest-pinned deployments.
6. Review Kubernetes NetworkPolicies and ServiceAccount permissions.
7. Establish and test off-node database backups.
8. Document and rehearse incident response and key rotation.

These recommendations are not presented as implemented features.

## 13. Related Documentation

- [CI/CD](CI_CD.md)
- [Kubernetes](KUBERNETES.md)
- [Monitoring](MONITORING.md)
- [Terraform](TERRAFORM.md)
- [Project README](../README.md)
