# Engineering Validation Platform (EVP)

A DevOps and Cloud Engineering portfolio project based on a simulated automotive Electronic Control Unit (ECU) validation system.

The application simulates an automotive ECU validation workflow, while the primary focus of this project is the design, implementation and operation of a DevOps infrastructure covering containerisation, CI/CD, Kubernetes, Infrastructure as Code, monitoring and security.

## Project Overview

In automotive engineering, Electronic Control Units (ECUs) are tested under different operating conditions, including voltage, current and communication timing.

The Engineering Validation Platform simulates the collection and reporting of these test results.

A Python simulator represents the test bench and generates synthetic ECU validation results. The Results API validates incoming requests and stores accepted results in PostgreSQL. A separate Reporting API retrieves the recorded results for analysis.

The project demonstrates how a small application can be packaged, deployed, monitored and managed using DevOps practices.

## Project Status

| Area | Status |
|---|---|
| Application services | Implemented |
| Docker and Docker Compose | Implemented |
| Unit testing | Implemented |
| Kubernetes on Proxmox K3s | Deployed and verified |
| GitHub Actions CI/CD | Implemented and verified |
| Container registry | GHCR |
| Terraform AWS infrastructure | Provisioned and tested; subsequently destroyed |
| Prometheus and Grafana | Implemented |
| DevSecOps | Multiple security controls implemented |
| Disaster recovery | Strategy documented; full restore not yet verified |

The active demonstration environment is a **single-node K3s Kubernetes cluster on a Proxmox virtual machine**.

AWS infrastructure was provisioned temporarily using Terraform and later destroyed to avoid unnecessary cloud costs.

## Application Architecture

The system consists of four main components:

### Test Simulator

A Python application representing an ECU test bench.

- Generates synthetic ECU test measurements.
- Produces PASS/FAIL verdicts.
- Sends results to the Results API through HTTP requests.
- Supports batch and continuous simulation modes.

### Results API

A FastAPI application responsible for receiving and storing ECU test results.

- Receives results through REST endpoints.
- Authenticates requests using `X-API-Key`.
- Validates incoming JSON data.
- Writes accepted results to PostgreSQL using a database writer role.
- Exposes health, readiness and Prometheus metrics endpoints.

### PostgreSQL

The relational database used to store ECU test results.

- Maintains persistent application data.
- Uses separate writer and reader database roles.
- Supports version-controlled database schema migrations through Alembic.
- Uses persistent storage in the Kubernetes environment.

### Reporting API

A separate FastAPI application providing read-only reporting functionality.

- Retrieves stored ECU test results.
- Provides summaries and reporting endpoints.
- Connects using a restricted PostgreSQL reader role.
- Exposes health, readiness and Prometheus metrics endpoints.

## High-Level Architecture

```mermaid
flowchart TD
    DEV["Source Code / GitHub"]
    CI["GitHub Actions"]
    GHCR["GitHub Container Registry"]
    TS["Tailscale + Restricted SSH"]
    K3S["Proxmox VM / K3s Kubernetes"]

    SIM["ECU Test Simulator"]
    RES["Results API"]
    DB[("PostgreSQL + PVC")]
    REP["Reporting API"]
    PROM["Prometheus"]
    GRAF["Grafana"]

    DEV --> CI
    CI -->|"Tests and image builds"| GHCR
    CI -->|"Deployment"| TS
    TS --> K3S
    GHCR -->|"Container images"| K3S

    K3S --- SIM
    K3S --- RES
    K3S --- DB
    K3S --- REP
    K3S --- PROM
    K3S --- GRAF

    SIM -->|"HTTP POST + API key"| RES
    RES -->|"Writer role"| DB
    REP -->|"Reader role"| DB

    RES -->|"/metrics"| PROM
    REP -->|"/metrics"| PROM
    PROM --> GRAF
```

The Simulator is run as a Kubernetes Job for controlled test execution. Results API, Reporting API and PostgreSQL are managed as long-running Kubernetes workloads.

## Technology Stack

| Category | Technologies |
|---|---|
| Application | Python 3.12, FastAPI |
| Database | PostgreSQL, Alembic |
| Testing | pytest |
| Containers | Docker, Docker Compose |
| Container registry | GitHub Container Registry |
| Orchestration | Kubernetes, K3s, k3d |
| CI/CD | GitHub Actions |
| Deployment connectivity | Tailscale, SSH |
| Infrastructure as Code | Terraform, AWS |
| Monitoring | Prometheus, Grafana |
| Security | Trivy, Gitleaks, Kubernetes Secrets, RBAC |

## Docker and Environments

The application services are packaged as Docker images and published to GHCR.

Multi-platform images support `linux/amd64` and `linux/arm64`.

Two Docker Compose configurations are provided:

- `compose.dev.yaml` — development environment.
- `compose.prod.yaml` — production-like environment.

These configurations were used for local validation and, separately, for testing application deployment on a temporary AWS EC2 instance.

The production-like configuration is not presented as a fully operational production environment.

See [Dockerization Guide](docs/DOCKER.md) and [Development and Production Environments](docs/ENVIRONMENTS.md).

## Kubernetes Deployment

The final demonstration environment runs on K3s inside a Proxmox virtual machine.

The Kubernetes environment includes:

- PostgreSQL, Results API and Reporting API Deployments.
- ClusterIP Services for internal communication.
- Kubernetes Secrets for application credentials.
- PersistentVolumeClaims for persistent data.
- Database migration and Simulator Jobs.
- Resource requests and limits.
- Readiness and liveness probes.

A local k3d cluster was used during earlier implementation and testing.

The Proxmox environment is a single-node proof of concept. It provides Kubernetes Pod recovery but not multi-node high availability.

See [Kubernetes Deployment Guide](docs/KUBERNETES.md).

## CI/CD Pipeline

GitHub Actions automates the delivery workflow.

On Pull Requests to supported branches, the pipeline:

1. Executes automated unit tests.
2. Builds Docker images for all three application services.
3. Does not publish the images or deploy to Proxmox.

On trusted pushes to `dev`, the pipeline additionally:

4. Publishes versioned images to GHCR.
5. Establishes a Tailscale connection.
6. Connects through a restricted SSH deployment identity.
7. Updates Results API and Reporting API images in Proxmox Kubernetes.
8. Waits for the Kubernetes deployments to become ready.

The workflow uses Git commit SHA values as Docker image tags.

A successful deployment was verified by comparing the GitHub Actions commit with the image tags configured in Kubernetes.

See [CI/CD Documentation](docs/CI_CD.md).

## Automated Testing

The project includes unit tests for the three application components.

At the time of final validation:

| Service | Passing unit tests |
|---|---:|
| Results API | 441 |
| Reporting API | 394 |
| Simulator | 375 |
| **Total** | **1,210** |

The test results demonstrate automated functional validation, not production load testing or a particular code-coverage percentage.

An end-to-end Kubernetes verification also submitted three synthetic ECU test results successfully:

- Three accepted results.
- Three PASS verdicts.
- Zero FAIL verdicts.

See [Testing Documentation](docs/TESTING.md).

## Monitoring

Prometheus and Grafana are deployed in the Kubernetes environment.

Both APIs expose Prometheus-compatible `/metrics` endpoints.

Prometheus collects metrics every 15 seconds, and Grafana visualizes:

- Total ECU test results.
- PASS and FAIL counts.
- Results grouped by test type.
- Results API scrape status.
- Reporting API scrape status.
- Rejected results.

Prometheus `up = 1` indicates a successful scrape; it is not equivalent to a guarantee of 100% application uptime.

See [Monitoring Documentation](docs/MONITORING.md).

## Infrastructure as Code

Terraform was used to provision and validate a temporary AWS environment.

The infrastructure included:

- VPC.
- Public and private subnets.
- Routing configuration.
- Internet Gateway.
- Security group.
- EC2 instance.

The EC2 environment was used to test application deployment with Docker Compose.

After validation, all 13 Terraform-managed AWS resources were destroyed to prevent continuing costs.

The Terraform implementation is maintained in `terraform/aws/` and has been merged into the `dev` branch.

The active Proxmox virtual machine is not provisioned by this AWS Terraform configuration.

See [Terraform Documentation](docs/TERRAFORM.md).

## Security

The project incorporates several security controls:

- API key authentication for submitting test results.
- Separate PostgreSQL writer and reader roles.
- Kubernetes Secrets for runtime credentials.
- Restricted GitHub Actions token permissions.
- Docker image vulnerability analysis using Trivy.
- Git-history secret scanning with Gitleaks.
- Tailscale access control for the CI deployment identity.
- SSH host-key verification and restricted deployment command.
- Kubernetes RBAC limiting the CI deployment identity to selected application Deployments.

Trivy scanning identified vulnerabilities that were partially reduced through image updates. The project does not claim that all known vulnerabilities were eliminated or that image scanning is automatically enforced by the current CI/CD pipeline.

See [Security and DevSecOps Documentation](docs/SECURITY.md).

## Disaster Recovery and Limitations

Kubernetes manages the desired number of application Pods and can replace failed Pods when the cluster node remains available.

However, the current single-node environment has important limitations:

- No multi-node failover.
- PostgreSQL persistence through a PVC is not equivalent to an off-node database backup.
- Database backup and restore procedures require further implementation and verification.
- Application image rollback has not been validated as a complete recovery exercise.
- Rebuilding the entire Kubernetes environment after VM loss has not been tested end to end.

A production-oriented recovery approach would include automated off-node database backups, restore testing, infrastructure rebuild procedures and tested rollback steps.

See [Disaster Recovery Documentation](docs/DISASTER_RECOVERY.md).

## Repository Documentation

- [Application Specification](docs/APP_SPEC.md)
- [Dockerization Guide](docs/DOCKER.md)
- [Development and Production Environments](docs/ENVIRONMENTS.md)
- [Kubernetes Deployment Guide](docs/KUBERNETES.md)
- [CI/CD Documentation](docs/CI_CD.md)
- [Testing Documentation](docs/TESTING.md)
- [Terraform Documentation](docs/TERRAFORM.md)
- [Monitoring Documentation](docs/MONITORING.md)
- [Security and DevSecOps Documentation](docs/SECURITY.md)
- [Disaster Recovery Documentation](docs/DISASTER_RECOVERY.md)

## Project Outcome

The Engineering Validation Platform demonstrates a DevOps workflow from application containerization and automated testing to image publication, Kubernetes deployment, infrastructure provisioning, security controls and operational monitoring.

The project was designed as a learning and portfolio environment, with explicit acknowledgement of the additional controls needed before production operation.
