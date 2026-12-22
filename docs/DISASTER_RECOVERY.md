# Disaster Recovery — Engineering Validation Platform

## 1. Overview

This document describes the disaster recovery strategy, recovery
procedures, current capabilities, and limitations of the Engineering
Validation Platform (EVP).

EVP runs on a single-node Proxmox-hosted K3s cluster. Its persistent
application data is stored in PostgreSQL 16.

This document distinguishes:

- Recovery mechanisms already verified.
- Proposed backup and restore procedures.
- Operational dependencies.
- Recovery capabilities that have not yet been tested.

The project is a development and demonstration environment, not a
production-ready high-availability platform.

## 2. Current Infrastructure

| Component | Configuration |
|---|---|
| Virtualisation | Proxmox VE |
| Kubernetes | Single-node K3s |
| Application namespace | evp-dev |
| Database | PostgreSQL 16 |
| Database Deployment | postgres |
| Database name | evp |
| Database PVC | postgres-data |
| StorageClass | local-path |
| PVC capacity request | 1 GiB |
| Access mode | ReadWriteOnce |
| Deployment strategy | Recreate |
| Container registry | GitHub Container Registry |
| CI/CD | GitHub Actions |
| Remote deployment | Tailscale and restricted SSH |

PostgreSQL mounts the persistent volume at:

`/var/lib/postgresql/data`

The PGDATA environment variable is:

`/var/lib/postgresql/data/pgdata`

The PostgreSQL image is currently referenced as `postgres:16`.

The minor image version and image digest are not pinned in the
development manifest.

## 3. Recovery Objectives and Current Status

Formal Recovery Point Objective (RPO) and Recovery Time Objective
(RTO) targets have not been established or measured.

A practical future target would require:

- Defining acceptable data loss.
- Establishing backup frequency.
- Recording backup duration and success.
- Testing restoration onto an independent environment.
- Measuring the time to restore service.
- Validating recovered application data.

Current verification status:

| Scenario | Status |
|---|---|
| Application deployment on K3s | Verified |
| PostgreSQL persistence after Pod replacement | Verified locally |
| CI/CD deployment of API updates | Verified |
| Off-node database backup | Not verified |
| Restore from database backup | Not verified |
| Complete Proxmox VM recovery | Not verified |
| Full cluster reconstruction | Not verified |
| End-to-end disaster recovery exercise | Not performed |

No claim of a tested RPO or RTO is made.

## 4. Data Persistence

The PostgreSQL PersistentVolumeClaim is defined in:

`k8s/dev/postgres-pvc.yaml`

Its properties include:

```yaml
accessModes:
  - ReadWriteOnce
storageClassName: local-path
resources:
  requests:
    storage: 1Gi
```

The PostgreSQL Deployment uses the PVC `postgres-data`.

This separates database files from the ordinary container
filesystem.

A PostgreSQL Pod can be replaced while its PVC remains bound,
provided the underlying storage is available and the volume
can be reattached.

However, local-path storage resides on the Kubernetes node.

It is not a replicated or off-node backup solution.

Deleting a PVC or losing the underlying disk can cause data loss.

## 5. Proposed Database Backup Strategy

PostgreSQL logical backups using `pg_dump` are recommended for this
development project.

A proposed policy is:

1. Take a daily database backup.
2. Take an additional backup before significant database changes.
3. Save backups outside the PostgreSQL Pod.
4. Copy backups to storage outside the Proxmox VM.
5. Protect backup files with restricted access and encryption.
6. Establish and document a retention policy.
7. Periodically test restoration to an isolated environment.

This is a recommended strategy, not an implemented automated
backup schedule.

### 5.1 Example logical backup

The following is an example procedure for the Proxmox K3s VM.

Do not run it as part of the documentation update.

First, create a restricted local backup directory:

```bash
umask 077
mkdir -p "$HOME/evp-backups"
```

Create a timestamped backup filename:

```bash
BACKUP_FILE="$HOME/evp-backups/evp_$(date -u +%Y%m%dT%H%M%SZ).dump"
```

Generate the database archive:

```bash
sudo k3s kubectl exec -n evp-dev deployment/postgres -- \
  pg_dump -U postgres -d evp -Fc > "$BACKUP_FILE"
```

The `pg_dump` command executes inside the PostgreSQL container.

The output redirection writes the archive onto the VM, not into
the container filesystem.

The `-Fc` option creates a PostgreSQL custom-format archive.

This format supports restoration using `pg_restore`.

### 5.2 Verify the backup

Check that a nonempty backup file was created:

```bash
test -s "$BACKUP_FILE"
```

Read the archive inventory using PostgreSQL tools inside the Pod:

```bash
sudo k3s kubectl exec -i -n evp-dev deployment/postgres -- \
  pg_restore -l < "$BACKUP_FILE"
```

Calculate a checksum:

```bash
sha256sum "$BACKUP_FILE"
```

These checks can detect some backup problems, but they do not
prove that the database can be restored successfully.

A separate restore test is still necessary.

### 5.3 Off-node backup storage

A database archive left only on the Proxmox VM may be lost
together with that VM or its storage.

Backups should therefore be transferred to independent,
access-controlled storage.

Suitable options include an encrypted backup repository, a
separate backup server, or an appropriately secured object
storage service.

The destination and transfer mechanism must be configured
before claiming off-node backup protection.

No verified off-node backup destination is currently documented.

## 6. Database Restore Procedure

Restoration is a proposed recovery procedure.

It has not yet been successfully tested end to end.

A restore should first be performed in an isolated recovery
environment, not directly against the running EVP database.

### 6.1 Prepare the recovery environment

1. Provision a separate Kubernetes recovery environment.
2. Use a PostgreSQL version compatible with the backup.
3. Create the required application namespace.
4. Restore the required Kubernetes Secrets securely.
5. Provide the PostgreSQL initialization ConfigMap.
6. Provision a new database PVC.
7. Start PostgreSQL and confirm that it is healthy.
8. Ensure the required database roles exist.

The initialization script is:

`docker/postgres/init/01-create-roles.sh`

It creates and configures the `evp_writer` and `evp_reader`
database identities.

PostgreSQL initialization scripts run only when the data
directory is initialized for the first time.

### 6.2 Restore the archive

For a prepared, isolated recovery database, an example
command is:

```bash
sudo k3s kubectl exec -i -n evp-recovery deployment/postgres -- \
  pg_restore --exit-on-error -U postgres -d evp < "$BACKUP_FILE"
```

This example assumes:

- A recovery namespace named `evp-recovery` exists.
- PostgreSQL is running there.
- The target database is prepared and contains no conflicting
  application schema.
- The required PostgreSQL roles already exist.
- The archive file is available on the command-running machine.

Do not execute this against a live database without a separately
reviewed restore plan and an additional backup.

Database ownership and role permissions must be checked after
restoration.

Do not automatically run old initialization or migration Jobs
over restored database objects without reviewing their effects.

### 6.3 Validate restored data

After restoration:

1. Confirm that the application tables exist.
2. Check the `alembic_version` table.
3. Compare expected record counts.
4. Verify database role privileges.
5. Start compatible Results API and Reporting API versions.
6. Verify health and readiness endpoints.
7. Test a read-only Reporting API request.
8. Perform an approved write test in the isolated environment.

A successful command exit alone is insufficient to confirm
complete application recovery.

## 7. Application Container Recovery

The Results API and Reporting API are Kubernetes Deployments.

Kubernetes can recreate failed application Pods while the
node, cluster control plane, image registry and required
configuration remain available.

Useful diagnostic commands on the K3s VM:

```bash
sudo k3s kubectl get deployments,pods -n evp-dev
sudo k3s kubectl describe deployment/results-api -n evp-dev
sudo k3s kubectl logs -n evp-dev deployment/results-api
```

Check rollout completion:

```bash
sudo k3s kubectl rollout status deployment/results-api -n evp-dev
sudo k3s kubectl rollout status deployment/reporting-api -n evp-dev
```

Recovery dependencies include:

- Accessible container images.
- Kubernetes Secrets.
- Working internal Services.
- A healthy database.
- Compatible database schema.
- Sufficient node resources.

The CI/CD workflow can redeploy API image updates to the
existing Proxmox cluster.

It does not automatically reconstruct the entire cluster
or restore the database.

## 8. Kubernetes Node or VM Failure

The Proxmox K3s environment consists of a single node.

Loss of that VM can interrupt the application and monitoring
services simultaneously.

Because PostgreSQL uses local-path storage, creating a new
K3s node does not automatically recover the original database
files.

A proposed full-node recovery sequence is:

1. Determine the failure and assess data integrity.
2. Preserve available backups and forensic evidence.
3. Restore a verified VM backup or provision a replacement VM.
4. Restore or install the required K3s cluster configuration.
5. Re-establish Tailscale private connectivity.
6. Restore restricted SSH access and deployment controls.
7. Recreate namespaces, RBAC and required Secrets.
8. Provision PostgreSQL and its storage.
9. Restore PostgreSQL from an independent validated backup.
10. Restore compatible application deployments and Services.
11. Deploy Prometheus and Grafana separately.
12. Verify application functionality and monitoring.
13. Re-enable automated deployment only after validation.

If the SSH host key or private network address changes,
the GitHub Actions deployment configuration must be reviewed.

Do not bypass SSH host-key verification to make a restored
deployment connect.

The complete sequence has not been tested.

## 9. Infrastructure as Code Recovery

The EVP repository contains Terraform files under:

`terraform/aws/`

These files provision AWS infrastructure such as:

- VPC and subnets.
- Route tables and Internet Gateway.
- Security group.
- EC2 instance.

The AWS infrastructure was provisioned during the project
and subsequently destroyed to avoid ongoing costs.

Reapplying Terraform would create AWS resources and could
incur cloud charges.

It would not automatically:

- Recreate the current Proxmox VM.
- Restore PostgreSQL database contents.
- Restore Kubernetes Secrets.
- Rebuild the Proxmox-hosted K3s configuration.
- Re-establish the complete application deployment.

The current Proxmox environment is not managed by the
repository's AWS Terraform configuration.

A reproducible Proxmox infrastructure definition remains
a future improvement.

See [Terraform](TERRAFORM.md).

## 10. Application Rollback

A failed application update may be recoverable by restoring
an earlier Kubernetes Deployment revision.

Inspect available revisions:

```bash
sudo k3s kubectl rollout history deployment/results-api -n evp-dev
```

Example rollback command:

```bash
sudo k3s kubectl rollout undo deployment/results-api -n evp-dev
```

Verify the result:

```bash
sudo k3s kubectl rollout status deployment/results-api -n evp-dev
```

These are operational examples, not evidence that a
complete rollback drill has been performed.

Rollback requires a usable previous revision and an
available compatible container image.

The next successful CI/CD deployment may replace the
manually rolled-back image.

Rolling back an application Deployment does not automatically
roll back PostgreSQL data or Alembic migrations.

Database schema compatibility must be assessed separately.

## 11. Monitoring Recovery

Prometheus and Grafana run in the `monitoring` namespace.

Each uses a PersistentVolumeClaim backed by local-path storage.

Their application configuration is defined in the repository
under `monitoring/`.

After a cluster rebuild:

1. Recreate the monitoring namespace.
2. Restore the Grafana admin Secret securely.
3. Deploy the monitoring ConfigMaps, PVCs and Services.
4. Deploy Prometheus and Grafana.
5. Check Pod readiness.
6. Verify both application scrape targets.
7. Verify the Grafana datasource and dashboard.

Prometheus historical time-series data and Grafana runtime data
cannot be assumed recoverable without suitable backups.

The configured Prometheus retention limits are three days
and 512 MB.

## 12. Recovery Limitations

Current limitations:

- Single-node Kubernetes cluster.
- Single PostgreSQL replica.
- Node-local persistent volumes.
- No verified off-node database backup.
- No documented successful database restore drill.
- No verified full-VM recovery.
- No multi-node high availability.
- No automated failover.
- No measured RPO or RTO.
- No fully automated Proxmox infrastructure reconstruction.
- No verified recovery of historical monitoring data.
- No confirmed application-and-database rollback drill.

The project demonstrates application orchestration, persistent
storage, deployment automation and recovery planning.

It must not be presented as a fully tested disaster recovery
implementation.

## 13. Recommended Next Improvements

1. Implement scheduled PostgreSQL backups.
2. Transfer encrypted backups to independent storage.
3. Define retention and backup monitoring.
4. Test restoration in a separate environment.
5. Define measurable RPO and RTO objectives.
6. Implement and verify Proxmox VM backup procedures.
7. Automate cluster bootstrap and configuration recovery.
8. Test application rollback with database compatibility checks.
9. Record the results of a complete disaster recovery exercise.

## 14. Related Documentation

- [Kubernetes](KUBERNETES.md)
- [CI/CD](CI_CD.md)
- [Monitoring](MONITORING.md)
- [Security](SECURITY.md)
- [Terraform](TERRAFORM.md)
- [Project README](../README.md)
