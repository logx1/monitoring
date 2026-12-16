# Monitoring Stack

A local, Docker Compose-based monitoring lab for four sample web applications. Prometheus scrapes application and container metrics, Grafana provides dashboards, and Thanos extends Prometheus with object-storage-backed historical blocks using Garage as an S3-compatible store.

## Architecture

```mermaid
flowchart LR
    User[Client / load_services.sh] --> Apps[Sample apps<br/>.NET · Go · Node.js · Python]
    Apps -->|HTTP requests| User
    Prometheus[Prometheus] -->|scrape /metrics every 5s| Apps
    Prometheus -->|scrape :8080| CAdvisor[cAdvisor]
    Prometheus -->|local TSDB blocks| TSDB[(prometheus_data volume)]
    TSDB -->|read by| Sidecar[Thanos Sidecar]
    Sidecar -->|uploads completed blocks via S3 API| Garage[(Garage bucket: thanos<br/>garage_data volume)]
    Store[Thanos Store] -->|reads historical blocks| Garage
    Sidecar -->|live StoreAPI data| Query[Thanos Query]
    Store -->|historical StoreAPI data| Query
    Grafana[Grafana] -->|Prometheus-compatible queries| Prometheus
    Grafana -. optional historical datasource .-> Query
```

### Metric and data flow

1. A client calls an application endpoint. Each sample app exposes its Prometheus metrics at `/metrics` on port `5000` inside the Compose network. Request counters and latency histograms are updated by application requests; the Node.js app also exports default process/runtime metrics.
2. Prometheus scrapes the four apps and cAdvisor every five seconds, as configured in [prometheus.yaml](prometheus.yaml). cAdvisor exposes container-level metrics on port `8080` inside the network.
3. Scraped samples are written to Prometheus's local TSDB, persisted in the named volume `prometheus_data`. The Compose command sets both the minimum and maximum TSDB block duration to two minutes.
4. Thanos Sidecar reads the Prometheus TSDB and exposes recent/live data to Thanos Query. It also uploads completed TSDB blocks to Garage through its S3-compatible API.
5. Thanos Store reads historical blocks from the `thanos` bucket in Garage. Thanos Query combines data from the Sidecar and Store into one Prometheus-compatible query endpoint.
6. Grafana is the visualization UI. It is included in Compose, but this repository does not provision a Grafana data source or dashboards automatically; add a data source in Grafana before creating/importing dashboards.

Prometheus scrape targets use Compose-network hostnames (`dotnetapp`, `goapp`, `nodejsapp`, `pythonapp`, and `cadvisor`) and their internal ports—not the host-published ports. **Thanos Query does not scrape Prometheus or Thanos Store.** It discovers and queries two StoreAPI endpoints configured in Compose: `thanos-sidecar:10901` for recent/live data from Prometheus's TSDB, and `thanos-store:10905` for historical blocks in Garage. The Sidecar is the bridge between Prometheus and Query. Grafana currently connects directly to Prometheus only if you configure that data source; it does not automatically use Thanos Query.

## Components and URLs

| Component | Purpose | Host URL / port |
| --- | --- | --- |
| .NET sample app | HTTP endpoint and request metrics | `http://localhost:8080/` |
| Go sample app | HTTP endpoint and request metrics | `http://localhost:8081/` |
| Node.js sample app | HTTP endpoint, request and runtime metrics | `http://localhost:8082/` |
| Python sample app | HTTP endpoint and request metrics | `http://localhost:8083/` |
| cAdvisor | Container resource metrics | `http://localhost:8084/` |
| Prometheus | Scrape status, graph and PromQL | `http://localhost:9090/` |
| Grafana | Dashboards and data-source configuration | `http://localhost:3000/` |
| Garage S3 API | Object storage for Thanos blocks | `http://localhost:8085/` |
| Garage admin API | Local Garage administration | `http://127.0.0.1:3903/` |
| Thanos Sidecar | HTTP/metrics endpoint; StoreAPI gRPC on `10901` | `http://localhost:10902/` |
| Thanos Query | Prometheus-compatible query UI/API | `http://localhost:10904/` |
| Thanos Store | StoreAPI gRPC on `10905`; HTTP/metrics on `10906` | Not published to host |

Grafana's initial credentials are `admin` / `admin` (the Compose configuration may require a password change on first sign-in). These are development defaults only; do not use them in a shared or production deployment.

## Start the stack

From the repository root, build and start the services:

```sh
docker compose --env-file .env.example up --build
```

To stop the stack:

```sh
docker compose down
```

To stop it and delete persisted Prometheus and Garage data as well:

```sh
docker compose down -v
```

The `prometheus_data` volume contains Prometheus's local time series database. The `garage_data` volume contains Garage metadata and objects, including uploaded Thanos blocks. Removing volumes is destructive.

## Explore and generate traffic

- Open Prometheus at `http://localhost:9090/targets` and confirm the scrape targets are `UP`.
- Query sample counters such as `go_request_operations_total`, `node_request_operations_total`, `python_request_operations_total`, and `dotnet_request_operations_total` in Prometheus.
- Open `http://localhost:10904/` to explore data through Thanos Query. Historical object-store data appears after Prometheus has completed blocks and the Sidecar has uploaded them; initial uploads are not instantaneous.
- In Grafana, add a Prometheus data source with URL `http://prometheus:9090` when Grafana runs in this Compose network. To query through Thanos instead, add another Prometheus-compatible data source with URL `http://thanos-query:10904`.
- Run `bash ./load_services.sh` to send repeated requests to all four apps. It accepts `HOST`, `ENDPOINT`, `ITERATIONS`, and `SLEEP_SECONDS` environment variables; defaults are `localhost`, `/`, `1000`, and `0` respectively.

## Configuration and persistence

- [docker-compose.yaml](docker-compose.yaml) defines the services, shared `prometheus` bridge network, host-port mappings, resource settings and named volumes.
- [prometheus.yaml](prometheus.yaml) defines scrape timing, external labels and scrape targets.
- [thanos/bucket.yml](thanos/bucket.yml) configures Thanos to use Garage's S3 API and the `thanos` bucket.
- [garage.toml](garage.toml) configures Garage's local data paths, S3 API and admin API.
- Compose loads `.env` by default. To load the checked-in example values instead, start it with `docker compose --env-file .env.example up --build`. Edit `.env.example` for local demo settings, or copy it to `.env` and use the normal Compose command. Keep real credentials out of source control. The bucket name must also match `bucket` in [thanos/bucket.yml](thanos/bucket.yml).

## Host-specific note

The cAdvisor service mounts the Docker socket using `${XDG_RUNTIME_DIR}/docker.sock` and mounts `/goinfre/abdel-ou/docker` as the container data directory. Those paths are host/environment-specific. If cAdvisor cannot start or reports no containers, adjust these mounts in the Compose file to match the Docker daemon socket and data-root on your machine. Exposing the Docker socket to cAdvisor grants substantial access to the host; keep this setup on a trusted local machine.

## Scope

This is a single-node learning/demo setup, not a production-ready highly available monitoring platform. The Compose `deploy.resources` settings describe service resource constraints, but support for those settings varies by Compose implementation. The sample apps and default credentials are intentionally simple; review security, storage, retention, backups, authentication and resource limits before using the stack beyond local development.
