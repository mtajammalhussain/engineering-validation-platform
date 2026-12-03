
# Kubernetes — Engineering Validation Platform

## 1. Overview

The Engineering Validation Platform (EVP) is deployed to a local Kubernetes cluster using k3d and k3s.

The deployment includes:

- PostgreSQL with persistent storage
- Results API and Reporting API
- Alembic database migration Job
- Simulator Job
- Kubernetes Services for internal communication
- Kubernetes Secrets for credentials
- ConfigMap for PostgreSQL initialization

The Kubernetes deployment has been successfully verified using an end-to-end simulation.

This configuration is intended for local development and learning, not production deployment.

## 2. Prerequisites and Cluster Setup

The deployment was tested using:

| Tool | Version |
|---|---|
| k3d | v5.9.0 |
| k3s | v1.35.5-k3s1 |
| kubectl | v1.36.1 |
| Kustomize | v5.8.1 |

Docker Desktop must be running.

Create the Kubernetes cluster:

```bash
k3d cluster create evp --servers 1 --agents 1
```

Verify the cluster:

```bash
kubectl config current-context
kubectl get nodes
```

Expected context: `k3d-evp`.

The cluster consists of one k3d server node and one agent node.

## 3. Kubernetes Architecture

All EVP application resources are deployed in the `evp-dev` namespace.

The Simulator runs as a Kubernetes Job and sends synthetic ECU test results to the Results API.

The Results API stores results in PostgreSQL using the `evp_writer` role.

The Reporting API retrieves results using the read-only `evp_reader` role.

Internal Service addresses:

| Service | Address |
|---|---|
| PostgreSQL | db:5432 |
| Results API | results-api:8001 |
| Reporting API | reporting-api:8002 |

PostgreSQL, Results API, and Reporting API run as Deployments with one replica each.

The migration and simulation tasks run as Kubernetes Jobs.


## 4. Namespace, Secrets and ConfigMap

Create the development namespace:

```bash
kubectl apply -f k8s/dev/namespace.yaml
```

### Database credentials

The PostgreSQL Deployment uses a Kubernetes Secret named `evp-db-credentials`.

Load the development environment variables from the project's trusted `.env` file:

```bash
set -a
source .env
set +a
```

Ensure that `POSTGRES_PASSWORD`, `EVP_WRITER_PASSWORD`, `EVP_READER_PASSWORD`, and `RESULTS_API_KEY` are set.

Create the database Secret:

```bash
kubectl create secret generic evp-db-credentials \
  -n evp-dev \
  --from-literal=POSTGRES_PASSWORD="$POSTGRES_PASSWORD" \
  --from-literal=EVP_WRITER_PASSWORD="$EVP_WRITER_PASSWORD" \
  --from-literal=EVP_READER_PASSWORD="$EVP_READER_PASSWORD"
```

Create the Results API authentication Secret:

```bash
kubectl create secret generic evp-results-api-key \
  -n evp-dev \
  --from-literal=RESULTS_API_KEY="$RESULTS_API_KEY"
```

These commands are intended for initial setup. Existing Secrets should be managed deliberately rather than recreated blindly.

The `.env` file and actual Secret values must not be committed to Git. Passing secrets through command-line arguments can expose them temporarily through process inspection; this approach is only intended for the local development lab.

### PostgreSQL initialization ConfigMap

The PostgreSQL initialization script is stored in:

`docker/postgres/init/01-create-roles.sh`

Create the ConfigMap:

```bash
kubectl create configmap postgres-init \
  -n evp-dev \
  --from-file=01-create-roles.sh=docker/postgres/init/01-create-roles.sh
```

The PostgreSQL Deployment mounts this script at `/docker-entrypoint-initdb.d` with executable permissions.

The script creates `evp_writer` and `evp_reader`, configures database permissions, and grants the reader role SELECT access to tables created by the writer role.

PostgreSQL initialization scripts execute only when the database data directory is initialized for the first time.

## 5. PostgreSQL and Persistent Storage

Create the PersistentVolumeClaim:

```bash
kubectl apply -f k8s/dev/postgres-pvc.yaml
```

The PVC requests 1 GiB using the `local-path` StorageClass.

Because this StorageClass uses `WaitForFirstConsumer`, the PVC may initially show `Pending`.

Deploy PostgreSQL and its internal Service:

```bash
kubectl apply -f k8s/dev/postgres-deployment.yaml
kubectl apply -f k8s/dev/postgres-service.yaml
```

Verify the resources:

```bash
kubectl get deployments,pods,pvc,svc -n evp-dev
```

Expected:

- PostgreSQL Deployment: `1/1` available
- PostgreSQL Pod: `Running`
- PostgreSQL PVC: `Bound`
- Database Service: `db`, port `5432/TCP`

The PostgreSQL Deployment uses one replica and the `Recreate` update strategy.

The PVC stores database files independently of the PostgreSQL Pod's lifecycle. Pod replacement should not delete the database data.

Do not use `kubectl delete pvc` or delete the underlying persistent volume as part of normal application updates.

## 6. Database Migrations

Database schema migrations are performed with Alembic using a Kubernetes Job.

The migration Job is defined in:

`k8s/dev/migration-job.yaml`

The Job runs the command:

```bash
alembic upgrade head
```

It uses the Results API Docker image and connects to PostgreSQL using the `evp_writer` database role.

### Import the image into k3d

The local development image must be available in the cluster's container runtime:

```bash
k3d image import evp-results-api:patched -c evp
```

### Run the migration

```bash
kubectl apply -f k8s/dev/migration-job.yaml
```

Verify completion:

```bash
kubectl get jobs,pods -n evp-dev
kubectl logs -n evp-dev job/db-migration
```

The Job should show `Complete` with `1/1` completions.

Verify the database schema:

```bash
kubectl exec -n evp-dev deployment/postgres -- \
  psql -U postgres -d evp -c '\dt'
```

Expected application tables include:

- `alembic_version`
- `test_results`

The migration Job is intended to run to completion, not continuously.

Existing Jobs have largely immutable Pod templates. Updating a Job manifest does not necessarily update an existing Job, and rerunning migrations should be done deliberately.


## 7. Results API and Reporting API

Both APIs run as Kubernetes Deployments with one replica each.

### Import Docker images

The Results API image was imported earlier for database migrations.

Import the Reporting API image:

```bash
k3d image import evp-reporting-api:patched -c evp
```

The image names and tags must match those specified in the Deployment manifests.

### Deploy the APIs

```bash
kubectl apply -f k8s/dev/results-api-deployment.yaml
kubectl apply -f k8s/dev/results-api-service.yaml

kubectl apply -f k8s/dev/reporting-api-deployment.yaml
kubectl apply -f k8s/dev/reporting-api-service.yaml
```

### Verify Deployments

```bash
kubectl get deployments,pods,svc -n evp-dev
```

Expected:

- PostgreSQL Deployment: 1/1
- Results API Deployment: 1/1
- Reporting API Deployment: 1/1

### Database access

The Results API connects to PostgreSQL using `evp_writer`.

The Reporting API connects using `evp_reader`, which has SELECT-only access to the application tables.

Database credentials are retrieved from the Kubernetes Secret `evp-db-credentials`.

The Results API additionally retrieves `RESULTS_API_KEY` from `evp-results-api-key`.

### Services

The Results API is accessible within the namespace at:

`http://results-api:8001`

The Reporting API is accessible within the namespace at:

`http://reporting-api:8002`

Both Services use the `ClusterIP` type and select their respective application Pods through labels.

### Health and readiness checks

Both API Deployments use:

- `/health` for liveness checks
- `/ready` for readiness checks

Test the Results API locally:

```bash
kubectl port-forward -n evp-dev deployment/results-api 8001:8001
```

In a separate terminal:

```bash
curl -i http://localhost:8001/health
curl -i http://localhost:8001/ready
```

Both endpoints returned HTTP 200 during testing.

Stop the port-forward using Ctrl+C.

## 8. Simulator Kubernetes Job

The Simulator generates synthetic ECU validation results and sends them to the Results API.

It is configured as a Kubernetes Job rather than a continuously running Deployment.

The Job manifest is:

`k8s/dev/simulator-job.yaml`

### Import the image

```bash
k3d image import evp-simulator:patched -c evp
```

### Configuration

The development Job uses:

| Environment variable | Value |
|---|---|
| APP_ENV | dev |
| RESULTS_API_URL | http://results-api:8001 |
| RESULTS_API_KEY | Kubernetes Secret |
| SIM_MODE | once |
| SIM_BATCH_SIZE | 3 |

The application also defines these defaults:

- SIM_FAILURE_RATE: 0.08
- SIM_DEVICE_COUNT: 20

### Execute the Job

```bash
kubectl apply -f k8s/dev/simulator-job.yaml
```

Check its status:

```bash
kubectl get jobs,pods -n evp-dev
```

Inspect the logs:

```bash
kubectl logs -n evp-dev job/simulator
```

### Observed result

The Simulator produced three synthetic ECU test results.

Its logs reported:

```text
Batch done: 3 sent | 3 accepted | 0 rejected | 0 undelivered | 3 PASS | 0 FAIL
```

The Simulator Job completed successfully.

A completed Job Pod normally shows `0/1` readiness because its container has finished executing.

To repeat a simulation, create a new Job deliberately rather than expecting an already completed Job to execute again.

## 9. End-to-End Verification

The following complete workflow was successfully tested:

```text
Simulator Job
     |
     | HTTP POST
     v
Results API Service (results-api:8001)
     |
     v
Results API Deployment
     |
     | SQL INSERT
     v
PostgreSQL Service (db:5432)
     |
     v
PostgreSQL Database
     |
     | Read-only SQL SELECT
     v
Reporting API Deployment
     |
     v
Reporting API Service (reporting-api:8002)
```

### Verify PostgreSQL records

```bash
kubectl exec -n evp-dev deployment/postgres -- \
  psql -U postgres -d evp \
  -c "SELECT COUNT(*) FROM test_results;"
```

Observed result:

```text
 count
-------
     3
(1 row)
```

### Verify Reporting API

Start port forwarding:

```bash
kubectl port-forward -n evp-dev deployment/reporting-api 8002:8002
```

In another terminal:

```bash
curl -i http://localhost:8002/api/v1/reports/summary
```

Observed HTTP status:

```text
HTTP/1.1 200 OK
```

The Reporting API returned these summary values:

```json
{
  "total": 3,
  "passed": 3,
  "failed": 0,
  "pass_rate_percent": 100.0
}
```

The reporting endpoint uses a seven-day reporting window by default.

### Persistent storage verification

The PostgreSQL Deployment was updated, causing its Pod to be replaced.

The PVC remained `Bound` to the same persistent volume.

After replacement, querying `test_results` still returned three records.

This verified data persistence across a PostgreSQL Pod replacement in the local development cluster.

## 10. Resource Requests and Limits

CPU and memory requests/limits were configured for the long-running Deployments.

| Deployment | CPU request | CPU limit | Memory request | Memory limit |
|---|---|---|---|---|
| PostgreSQL | 100m | 500m | 128Mi | 512Mi |
| Results API | 100m | 500m | 128Mi | 256Mi |
| Reporting API | 100m | 500m | 128Mi | 256Mi |

CPU values use millicores:

- 100m = 0.1 CPU core
- 500m = 0.5 CPU core

Memory values use binary units:

- 128Mi = 128 mebibytes
- 512Mi = 512 mebibytes

Resource requests help Kubernetes schedule containers.

CPU limits restrict CPU consumption, while memory limits can cause containers to be terminated if their memory usage exceeds the limit.

These are initial development values, not production capacity measurements.

The migration and Simulator Jobs do not currently define CPU or memory requests/limits.

## 11. Troubleshooting

### ImagePullBackOff

An incorrect image reference caused the Results API Pod to enter `ImagePullBackOff`.

The correct local development image was:

`evp-results-api:patched`

The image must be available to the Kubernetes node running the Pod.

Useful commands:

```bash
kubectl describe pod POD_NAME -n evp-dev
docker image ls
k3d image import evp-results-api:patched -c evp
```

### CreateContainerConfigError

An incorrect Secret key reference caused a Results API container configuration failure.

Inspect Pod events:

```bash
kubectl describe pod POD_NAME -n evp-dev
```

Check that the Secret name and key match the existing Kubernetes Secret.

Also verify that database usernames use the correct PostgreSQL role names, such as `evp_writer`, rather than `evp-writer`.

### HTTP 404 from Reporting API

The following path returned HTTP 404:

`/summary`

The registered reporting route includes a prefix:

`/api/v1/reports/summary`

The full path returned HTTP 200.

### Pending PVC

The default k3d `local-path` StorageClass uses `WaitForFirstConsumer`.

The PVC may remain `Pending` until a Pod needs the storage.

After PostgreSQL was deployed, the PVC changed to `Bound`.

### Inspecting Kubernetes resources

```bash
kubectl get all -n evp-dev
kubectl get pvc -n evp-dev
kubectl describe pod POD_NAME -n evp-dev
kubectl logs -n evp-dev deployment/results-api
kubectl logs -n evp-dev deployment/reporting-api
kubectl logs -n evp-dev job/simulator
```

Kubernetes v1.33 and later deprecates the older Endpoints API.

EndpointSlice is the recommended replacement:

```bash
kubectl get endpointslices -n evp-dev \
  -l kubernetes.io/service-name=results-api
```

## 12. Security and Known Limitations

This Kubernetes deployment is intended for local development and learning.

### Implemented practices

- Separate Kubernetes development namespace
- Separate PostgreSQL writer and reader roles
- Kubernetes Secrets for database credentials and API authentication
- ConfigMap for database initialization
- PersistentVolumeClaim for PostgreSQL storage
- Non-root application containers
- API readiness and liveness probes
- CPU and memory requests/limits on long-running Deployments
- Internal ClusterIP Services
- Server-side manifest validation
- End-to-end application verification

### Known limitations

- The cluster is local and is not highly available.
- PostgreSQL has one replica and local persistent storage.
- The `local-path` StorageClass is not a production-grade shared storage solution.
- Secrets require additional access controls and encryption planning for production.
- Development image tags are mutable and are not pinned to immutable digests.
- The local deployment does not configure TLS or external Ingress.
- Container resource settings have not been sized using measured production workloads.
- Migration and Simulator Jobs do not have CPU/memory requests or limits.
- Additional container security hardening remains necessary.
- Previously identified container-image vulnerabilities require further remediation.
- Automated Kubernetes deployment, monitoring, backup, disaster recovery and production hardening remain future work.

The successful local Kubernetes deployment demonstrates application orchestration and service integration. It must not be interpreted as production readiness.
