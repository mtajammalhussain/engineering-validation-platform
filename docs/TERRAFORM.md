# Infrastructure as Code — Terraform and AWS

## 1. Overview

The Engineering Validation Platform (EVP) uses Terraform to provision AWS infrastructure for a Docker Compose application deployment.

**Cloud provider:** AWS
**Region:** eu-west-3 (Paris)
**Environment:** Development / demonstration
**Operating system:** Ubuntu Server 24.04 LTS
**Instance type:** t3.medium (2 vCPUs, 4 GiB RAM)

Terraform manages the AWS infrastructure. Docker Engine, Docker Compose and application deployment are configured separately after EC2 provisioning.

## 2. AWS Architecture

The infrastructure consists of:

- One VPC: `10.40.0.0/16`
- Public subnet: `10.40.1.0/24`
- Private subnet: `10.40.2.0/24`
- Internet Gateway
- Public route table with an internet route
- Private route table with local VPC routing
- Security group with outbound IPv4 access and SSH access restricted to one configured IP
- EC2 SSH public key registration
- Ubuntu EC2 instance with a 20 GiB gp3 root volume

The EC2 instance is deployed in the public subnet. The private subnet is provisioned but does not currently host application components.

The EC2 instance runs the following Docker Compose services:

| Service | Purpose |
|---|---|
| PostgreSQL 16 | Persistent test-results database |
| Results API | Receives and stores test results |
| Reporting API | Provides test-results reporting |
| Simulator | Executes simulated ECU tests on demand |

PostgreSQL and both APIs run continuously. The Simulator is executed as a one-time container.

The APIs bind to the EC2 loopback interface, and PostgreSQL is not published to the public internet.

## 3. Terraform Files

Terraform configuration is located in `terraform/aws/`.

| File | Purpose |
|---|---|
| `versions.tf` | Terraform CLI and AWS provider version constraints |
| `providers.tf` | AWS provider profile, region and default tags |
| `variables.tf` | Region and SSH access variables |
| `main.tf` | Network, security, key pair and EC2 resources |
| `outputs.tf` | EC2 instance ID, public IP and VPC ID |
| `.terraform.lock.hcl` | Selected provider versions and checksums |

The provider uses the local AWS CLI profile `liora-terraform`.

The SSH public key is read from `~/.ssh/evp_aws.pub`. This is a local machine dependency; another operator must provide a suitable public key at that path or update the configuration.

## 4. Prerequisites

- Terraform CLI
- AWS CLI configured with the required AWS permissions
- A local AWS profile named `liora-terraform`
- An SSH public key at `~/.ssh/evp_aws.pub`
- An authorized public IPv4 address for SSH access

Create a local `terraform/aws/terraform.tfvars` file:

```hcl
ssh_allowed_cidr = "YOUR_PUBLIC_IPV4/32"
```

This file must not be committed to Git.

The configuration uses Liora's restricted training account. Permissions and available AWS services must be checked before deployment.

## 5. Terraform Deployment

From the repository root:

```bash
terraform -chdir=terraform/aws init
terraform fmt -check -recursive terraform/aws
terraform -chdir=terraform/aws validate
terraform -chdir=terraform/aws plan
terraform -chdir=terraform/aws apply
```

Review the Terraform execution plan before approving infrastructure changes.

Retrieve infrastructure outputs:

```bash
terraform -chdir=terraform/aws output
```

Inspect managed resources:

```bash
terraform -chdir=terraform/aws state list
```

Check for configuration drift:

```bash
terraform -chdir=terraform/aws plan -detailed-exitcode
```

An exit code of `0` indicates that Terraform successfully detected no changes.

## 6. Docker Compose Application Deployment

After EC2 provisioning:

1. Connect to Ubuntu through SSH using the dedicated EVP key.
2. Install Docker Engine and Docker Compose.
3. Transfer `compose.prod.yaml` and the PostgreSQL initialization scripts to `~/evp`.
4. Authenticate to private GHCR packages with a short-lived read-only token.
5. Configure temporary application secrets in `~/evp/.env`.
6. Use verified GHCR image versions.
7. Start the database and application services.
8. Execute the existing database migration.
9. Run the Simulator and verify reporting results.

The application containers are started with:

```bash
sudo docker compose -f compose.prod.yaml up -d db results-api reporting-api
```

The database migration uses:

```bash
sudo docker compose -f compose.prod.yaml run --rm --no-deps \
  --entrypoint alembic results-api upgrade head
```

The Simulator is executed with:

```bash
sudo docker compose -f compose.prod.yaml \
  --profile simulation run --rm simulator
```

**Important:** Application deployment is currently a manual procedure and is not performed automatically by Terraform.

## 7. Deployment Verification

AWS infrastructure provisioning completed successfully on December 16, 2026.

Verification demonstrated:

- EC2 successfully launched on Ubuntu 24.04.5 LTS, AMD64.
- Docker Engine 29.1.3 and Docker Compose 2.40.3 installed.
- PostgreSQL, Results API and Reporting API healthy.
- Alembic migration created the application database schema.
- Simulator successfully submitted three ECU test results.
- PostgreSQL stored three test records.
- Reporting API returned three passed tests and zero failures.
- Reporting API pass rate: 100%.
- Final Terraform drift check returned exit code `0`.

The reporting endpoint used was:

```text
GET /api/v1/reports/summary
```

The verified application workflow was:

**Simulator → Results API → PostgreSQL → Reporting API**

## 8. Security and Limitations

This is a temporary learning and demonstration environment, not a production-ready deployment.

- AWS credentials are not stored in Terraform configuration.
- Terraform state is stored locally and excluded from Git.
- Local `.tfvars` files are excluded from Git.
- SSH ingress is restricted to a configured `/32` address.
- Both APIs bind to `127.0.0.1` on the EC2 instance.
- PostgreSQL is not exposed through a host port.
- The EC2 instance is in a public subnet.
- The database shares the EC2 host with the application.
- AWS Systems Manager access was unavailable for the training user.
- The EC2 root volume was deployed without encryption after a KMS-related launch failure. Only synthetic demonstration data should be used.
- Runtime credentials and registry tokens must be removed after the demonstration.
- The private subnet is not used by the current application deployment.
- Infrastructure and application deployment are not yet fully automated as a single process.

For a production deployment, storage encryption, secret management, infrastructure separation, remote Terraform state and automated application provisioning would require additional work.

## 9. Cleanup

Before destroying infrastructure, preserve any required evidence and confirm that no application data needs to be retained.

Stop the application containers on EC2 if necessary:

```bash
sudo docker compose -f compose.prod.yaml down
```

Remove registry authentication and temporary secrets before decommissioning.

From the Mac project directory, review the destruction plan:

```bash
terraform -chdir=terraform/aws plan -destroy
```

Then remove Terraform-managed resources when the demonstration is finished:

```bash
terraform -chdir=terraform/aws destroy
```

Review the proposed deletions before confirming.

`terraform destroy` removes the infrastructure managed by this Terraform state, including EC2 and its configured root volume. Application data on that volume will be lost.

Verify cleanup with Terraform state inspection and AWS resource checks.

## 10. Related Documentation

- `docs/APP_SPEC.md`
- `docs/DOCKER.md`
- `docs/ENVIRONMENTS.md`
- `docs/KUBERNETES.md`
- `docs/CI_CD.md`
- `docs/TESTING.md`
