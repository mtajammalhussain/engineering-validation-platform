# Monitoring — Engineering Validation Platform

## 1. Overview

The Engineering Validation Platform (EVP) uses Prometheus and Grafana
to monitor the Results API and Reporting API deployed on Kubernetes.

Prometheus collects application metrics. Grafana visualizes the
collected data through a provisioned dashboard.

The monitoring stack was initially developed locally and subsequently
deployed to the Proxmox-hosted K3s cluster.

The monitoring environment is intended for development, demonstration,
and observability learning rather than production-grade monitoring.

## 2. Architecture

```text
                    Grafana
                 Dashboard :3000
                       |
                       | Prometheus datasource
                       v
                   Prometheus
                 Service :9090
                       |
             Scrape every 15 seconds
                       |
             +---------+---------+
             |                   |
             v                   v
        Results API         Reporting API
       /metrics :8001       /metrics :8002
             |                   |
             +---------+---------+
                       |
               Namespace evp-dev

Prometheus and Grafana: namespace monitoring
```

The application Services are reached through Kubernetes internal DNS.

## 3. Kubernetes Resources

Monitoring manifests are stored under `monitoring/`.

```text
monitoring/
├── namespace.yaml
├── prometheus/
│   ├── configmap.yaml
│   ├── deployment.yaml
│   ├── pvc.yaml
│   └── service.yaml
└── grafana/
    ├── dashboard-configmap.yaml
    ├── dashboard-provider-configmap.yaml
    ├── dashboards/
    │   └── evp-overview.json
    ├── datasource-configmap.yaml
    ├── deployment.yaml
    ├── pvc.yaml
    └── service.yaml
```

Both applications run as single-replica Deployments in the
`monitoring` namespace.

## 4. Prometheus Configuration

Prometheus uses the image:

`prom/prometheus:v3.13.7`

The configuration is provided by the `prometheus-config` ConfigMap,
which is mounted read-only at `/etc/prometheus`.

The Prometheus configuration file is:

`/etc/prometheus/prometheus.yml`

### 4.1 Scrape interval

The global scrape interval is 15 seconds.

### 4.2 Scrape targets

| Job | Target | Metrics path |
|---|---|---|
| results-api | results-api.evp-dev.svc.cluster.local:8001 | /metrics |
| reporting-api | reporting-api.evp-dev.svc.cluster.local:8002 | /metrics |

Static Kubernetes Service DNS names are used instead of Kubernetes
service discovery.

Prometheus can access the application Services across namespaces
through the cluster network.

### 4.3 Metrics

The Results API exposes application-specific metrics, including:

- `evp_results_received_total`
- `evp_results_rejected_total`

These counters help observe successful result ingestion and
rejected requests.

The Reporting API exposes HTTP metrics provided through its
FastAPI instrumentation, including request counts, request sizes,
response sizes, and request-duration distributions.

Both applications provide metrics through the `/metrics` endpoint.

### 4.4 Persistent storage and retention

Prometheus stores time-series data at:

`/prometheus`

The directory is backed by the `prometheus-data` PersistentVolumeClaim.

Configured retention limits:

- Time: 3 days
- Size: 512 MB

Prometheus applies its retention policies to the local time-series
database. Data may be removed when retention limits are reached.

### 4.5 Health checks and resources

Readiness endpoint:

`/-/ready`

Liveness endpoint:

`/-/healthy`

| Resource | Request | Limit |
|---|---|---|
| CPU | 100m | 500m |
| Memory | 256Mi | 512Mi |

The Deployment uses the Recreate update strategy.

## 5. Grafana Configuration

Grafana uses the image:

`grafana/grafana:13.3.1`

Grafana listens on container port 3000.

### 5.1 Prometheus datasource

The datasource is provisioned automatically from the
`grafana-datasource` ConfigMap.

Datasource properties:

- Name: Prometheus
- UID: evp-prometheus
- Type: prometheus
- Access: proxy
- Default datasource: yes
- Editable: false

Datasource address:

`http://prometheus.monitoring.svc.cluster.local:9090`

### 5.2 Dashboard provisioning

The dashboard configuration is stored in Kubernetes ConfigMaps.

The repository includes:

- `grafana/dashboard-provider-configmap.yaml`
- `grafana/dashboard-configmap.yaml`
- `grafana/dashboards/evp-overview.json`

These are mounted into Grafana's provisioning and dashboard
directories.

The dashboard is provisioned from the deployed configuration
rather than requiring manual creation in the Grafana interface.

### 5.3 Authentication

Grafana admin credentials are obtained from the Kubernetes Secret:

`grafana-admin`

Required Secret keys:

- `admin-user`
- `admin-password`

Credentials must be provisioned securely before deploying Grafana.

Actual passwords and generated Secret files must not be committed
to the repository.

### 5.4 Persistent storage and health

Grafana stores its application data at:

`/var/lib/grafana`

This directory uses the `grafana-data` PersistentVolumeClaim.

Both readiness and liveness probes use:

`/api/health`

| Resource | Request | Limit |
|---|---|---|
| CPU | 100m | 500m |
| Memory | 256Mi | 768Mi |

The Deployment uses the Recreate update strategy.

## 6. Deployment

The monitoring stack was deployed to the Proxmox K3s environment.

The following commands assume the repository files are available
on the K3s virtual machine.

Create the namespace:

```bash
sudo k3s kubectl apply -f monitoring/namespace.yaml
```

Apply Prometheus resources:

```bash
sudo k3s kubectl apply -f monitoring/prometheus/
```

Before deploying Grafana, securely provision the `grafana-admin`
Secret with its two required keys.

Apply Grafana resources:

```bash
sudo k3s kubectl apply -f monitoring/grafana/
```

The directory-level commands apply the Kubernetes YAML manifests.
The dashboard JSON file is not itself a Kubernetes resource;
its content is supplied through the dashboard ConfigMap.

The monitoring configuration is not automatically deployed by
the application CI/CD workflow.

## 7. Verification

### 7.1 Kubernetes resources

```bash
sudo k3s kubectl get deployments,pods,svc,pvc -n monitoring
```

Expected:

- Prometheus Deployment: 1/1 Ready
- Grafana Deployment: 1/1 Ready
- Prometheus and Grafana Pods: Running
- PersistentVolumeClaims: Bound

### 7.2 Prometheus targets

Forward the Prometheus Service port:

```bash
sudo k3s kubectl port-forward -n monitoring svc/prometheus 9090:9090
```

Open the Prometheus interface from the machine where the
port-forward is listening:

`http://localhost:9090`

Example queries:

```promql
up{job="results-api"}
up{job="reporting-api"}
```

A value of 1 means Prometheus successfully scraped the target
at the latest evaluation point. It does not guarantee continuous
availability or end-to-end application correctness.

Both targets returned `up = 1` during the Proxmox verification.

### 7.3 Grafana

Forward the Grafana Service port:

```bash
sudo k3s kubectl port-forward -n monitoring svc/grafana 3000:3000
```

Open:

`http://localhost:3000`

Sign in using the configured Grafana admin credentials.

The provisioned Prometheus datasource and EVP dashboard should
be available.

For browser access from another computer, use an authenticated SSH
tunnel over the private Tailscale network rather than exposing the
monitoring Services publicly.

### 7.4 Application metrics

Inspect the Results API metrics from inside its Pod:

```bash
sudo k3s kubectl exec -n evp-dev deployment/results-api -- \
  python -c "import urllib.request; print(urllib.request.urlopen('http://127.0.0.1:8001/metrics').read().decode()[:2000])"
```

The address `127.0.0.1` refers to the Pod's own network namespace.

## 8. Verified Results

The Proxmox monitoring deployment was verified with:

- Prometheus and Grafana running in the `monitoring` namespace.
- Both application scrape targets reporting `up = 1`.
- Grafana connected to the Prometheus datasource.
- An EVP dashboard displaying application monitoring data.
- Three synthetic ECU test records successfully processed during
  the broader end-to-end deployment verification.

These observations verify the deployed monitoring integration;
they do not constitute a long-term reliability or performance test.

## 9. Security and Limitations

Implemented controls:

- Monitoring resources use a separate Kubernetes namespace.
- Services remain internal to the Kubernetes cluster.
- Grafana admin credentials are stored in a Kubernetes Secret.
- Prometheus and Grafana use persistent storage.
- CPU and memory requests and limits are configured.
- Health and readiness probes are configured.

Known limitations:

- Prometheus and Grafana each have one replica.
- Persistent storage uses single-node local-path volumes.
- No verified off-node monitoring-data backup or restore process.
- Retention is intentionally limited to three days and 512 MB.
- No Alertmanager-based notification workflow is configured.
- Static scrape targets require configuration changes when
  monitored Services change.
- No high-availability or production-scale monitoring is claimed.
- Monitoring manifests require a separate deployment process.

Persistent storage protects against ordinary Pod replacement,
but not necessarily against node or disk loss.

## 10. Related Documentation

- [Kubernetes](KUBERNETES.md)
- [CI/CD](CI_CD.md)
- [Terraform](TERRAFORM.md)
- [Project README](../README.md)
