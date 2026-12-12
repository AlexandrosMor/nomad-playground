# Payment Service

A small Spring Boot 3.5 service for exercising local orchestration, instance replacement, health probes, latency, and application errors. Payments are held in a concurrent in-memory map local to one process. They disappear on restart and are not shared across replicas.

## Architecture

Controllers handle HTTP and validation; `PaymentService` applies simulation settings and records metrics; `PaymentRepository` keeps payments in a `ConcurrentHashMap`; immutable records define requests and responses. Actuator exposes health, info, and Prometheus metrics. Lab-only admin endpoints configure instance-local behavior.

## Prerequisites and local startup

- Java 21
- Docker (optional)

Run `./gradlew clean build`, then `./gradlew bootRun`. Open `http://localhost:8080/` for the payment dashboard; the service API is also available on port 8080. Enable lab controls with `SPRING_PROFILES_ACTIVE=lab ./gradlew bootRun`. If port 8080 is already in use, stop the other process or set `SERVER_PORT`, for example `SERVER_PORT=8081 ./gradlew bootRun`, then open `http://localhost:8081/`.

For a one-command local launch, run `./run-local.sh`. It starts the app in the foreground through the Gradle wrapper, with the `lab` profile enabled by default. Open `http://localhost:8080/` to view instance health, version, uptime, and test transactions or create a payment. The dashboard refreshes its status and transaction list every 10 seconds. Set `SPRING_PROFILES_ACTIVE` before calling the script to choose another profile; pass extra Gradle arguments after the script name.

## Docker

Build the image and start a local container in the background:

```sh
docker build -t payment-service:3.0.0 .
docker run --rm -d --name payment-service-local \
  -p 8080:8080 \
  -e APP_VERSION=3.0.0 \
  -e INSTANCE_ID=local-container \
  -e SPRING_PROFILES_ACTIVE=lab \
  payment-service:3.0.0
```

Wait for Spring Boot to finish starting, then make a request:

```sh
docker logs -f payment-service-local
# Once the log says "Started PaymentServiceApplication", press Ctrl-C to leave log-follow mode.

curl -i http://localhost:8080/api/v1/payments \
  -H 'Content-Type: application/json' \
  -d '{"merchantId":"merchant-001","amount":100.50,"currency":"EUR","paymentMethod":"BANCONTACT"}'
```

The request returns HTTP `201 Created` and a JSON payment response, for example:

```json
{
  "paymentId": "generated-uuid",
  "merchantId": "merchant-001",
  "amount": 100.50,
  "currency": "EUR",
  "paymentMethod": "BANCONTACT",
  "status": "AUTHORIZED",
  "instanceId": "local-container",
  "version": "3.0.0",
  "createdAt": "2026-01-01T10:00:00Z"
}
```

Open `http://localhost:8080/` to use the dashboard in the container. Stop and remove the local container when finished with `docker stop payment-service-local`.

The multi-stage image builds with Java 21, runs on the Java 21 JRE as UID 10001, and receives SIGTERM for graceful shutdown. Buildx can target ARM64 and AMD64.

## Local Nomad environment (macOS Apple Silicon)

<a href="https://developer.hashicorp.com/nomad/docs"><img alt="HashiCorp Nomad logo" src="https://raw.githubusercontent.com/hashicorp/web-unified-docs/main/content/nomad/v1.11.x/img/logo-hashicorp.svg" width="260"></a>

Prerequisites: Docker Desktop, Nomad, `jq`, `curl`, `nc`, and the image build dependencies above. The scripts use the existing `payment.nomad.hcl` and run the Nomad dev agent without `sudo`, storing its data under `~/nomad-data`. The first startup opens Docker Desktop when needed and waits for its engine.

### How the Nomad setup works

`payment.nomad.hcl` is the desired deployment description. It asks Nomad to run one job named `payment-service`, with an `api` group containing three copies of the `payment-api` Docker task. Each container listens on port 8080. Nomad assigns a different host port to every allocation, so the services can run side by side. The task sets `INSTANCE_ID` to its allocation ID, which lets `/api/v1/info` identify the instance.

The normal startup path is:

1. `start.sh` takes a lifecycle lock so two start/stop operations cannot race.
2. It checks the Docker engine, opens Docker Desktop if needed, and waits up to `DOCKER_TIMEOUT`. It reuses the local image when available; `--build` always rebuilds it for `linux/arm64`.
3. It checks Nomad's `/v1/agent/self` response. A running agent is reused only when it is a dev agent using the expected data, allocation, and state directories. An incompatible listener on port 4646 is reported and left untouched.
4. If no agent is running, the script starts Nomad with `-dev`, `~/nomad-data`, `~/nomad-data/alloc`, and `~/nomad-data/state`. It records the process ID and start time and writes agent output to `~/nomad-data/nomad.log`.
5. After the Nomad API and local node are ready, it validates the job file. A small state file records the job-file hash and Docker image ID, so a later normal start can skip an unchanged job. A stopped, changed, or missing job is registered again.
6. It waits for three running allocations, reads each allocation's dynamic port from Nomad, and checks `/actuator/health` on each port before printing the endpoint summary.

The scripts use the Nomad API and CLI for allocation state. They use Docker's `com.hashicorp.nomad.alloc_id` label when the allocation response does not include a container ID. Ports and allocation IDs in the output therefore come from the running deployment, not fixed values in the scripts.

To call an instance deployed by Nomad, run `./status.sh` and use one of the `PORT` values it prints. For example, if it prints `28228`, send requests to `http://localhost:28228`:

```sh
curl -X POST http://localhost:28228/api/v1/payments \
  -H 'Content-Type: application/json' \
  -d '{"merchantId":"merchant-001","amount":100.50,"currency":"EUR","paymentMethod":"BANCONTACT"}'
```

Nomad assigns host ports dynamically, and they can change when allocations are replaced. Check `./status.sh` again after a redeploy. The three instances each keep their own in-memory payments.

`--build` rebuilds the local image and reschedules active allocations one at a time. Each replacement uses the refreshed local `payment-service:3.0.0` image. `restart.sh` runs the stop sequence followed by startup; `restart.sh --build` also rebuilds the image.

`stop.sh` asks Nomad to stop only the `payment-service` job, waits for its allocations to exit, then checks the saved PID, command line, and process start time before sending SIGTERM to an agent started by these scripts. An externally started compatible agent is left running. The image and Nomad data directories remain on disk. The script removes its deployment marker so a later start knows to register the stopped job again.

`status.sh` reads live state from Nomad and Docker, then calls the health and info endpoints for each allocation. `logs.sh all` finds active allocations and prefixes their application logs with the instance ID; `logs.sh alloc` selects one allocation. Agent logs are tailed from the configured log file when the agent was started by `start.sh`.

Each payment container has its own in-memory repository. Requests sent to different ports may reach different instances, and payment data is not synchronized between them. The dashboard is available at `http://localhost:<PORT>/` for each port printed by `./status.sh`; it shows that allocation's health, version, uptime, and test transactions. The Nomad scripts do not install Nomad or Docker, configure a production cluster, or stop Docker Desktop.

```sh
./start.sh             # build the image only if missing; deploy or reuse the current deployment
./start.sh --build     # rebuild for linux/arm64 and force a fresh application deployment
./status.sh            # inspect Docker, Nomad, allocations, container IDs, ports, health, and versions
./logs.sh agent        # last 100 lines from the Nomad agent
./logs.sh agent -f     # follow Nomad agent logs
./logs.sh all          # recent logs from active allocations, prefixed with instance IDs
./logs.sh all -f       # follow logs from all active allocations
./logs.sh alloc <allocation-id>       # recent application logs for one allocation
./logs.sh alloc <allocation-id> -f    # follow one allocation
./stop.sh              # stop this job and only the Nomad agent owned by start.sh
./restart.sh           # gracefully stop and start
./restart.sh --build   # gracefully stop, rebuild the image, and redeploy
```

`start.sh` discovers host ports from Nomad's allocation data and checks `/actuator/health` on every running instance. `status.sh` shows live allocation, container, port, health, and version values. `stop.sh` preserves the image, Nomad data, and Docker Desktop. It will not stop an agent unless its recorded PID, command line, and process start time match the exact dev agent started by this project. A compatible externally started dev agent may serve the job, but remains running when `stop.sh` is called. `logs.sh agent` reads `~/nomad-data/nomad.log` when the agent was started by these scripts; an external agent writing logs elsewhere will not have that file. If another Nomad listener is using port 4646 with an incompatible configuration, startup exits with an explanation and leaves it untouched.

The scripts accept timeout overrides in seconds: `DOCKER_TIMEOUT` (120), `NOMAD_TIMEOUT` (90), `DEPLOY_TIMEOUT` (180), `HEALTH_TIMEOUT` (60), `STOP_TIMEOUT` (60), and `LIFECYCLE_LOCK_TIMEOUT` (90). `RETRY_INTERVAL` defaults to 2 seconds. Set `PSP_NOMAD_DATA_DIR` to use a different persistent data directory. `NOMAD_ADDR` can select an API URL, but it must point to the compatible local dev agent described above.

On `--build`, the script reschedules allocations one at a time after the image rebuild. This creates new containers from the updated local image tag without changing the existing job's application configuration.

## API examples

The examples in this section use port 8080 for `./run-local.sh` or the standalone Docker command above. When the application is deployed through Nomad, use a dynamic `PORT` from `./status.sh` instead of 8080.

Create a payment:

```sh
curl -i localhost:8080/api/v1/payments -H 'Content-Type: application/json' -d '{"merchantId":"merchant-001","amount":100.50,"currency":"EUR","paymentMethod":"BANCONTACT"}'
```

Retrieve/list payments: `curl localhost:8080/api/v1/payments/{paymentId}` and `curl localhost:8080/api/v1/payments`.

Instance information: `curl localhost:8080/api/v1/info`.

Health and metrics:

```sh
curl localhost:8080/actuator/health
curl localhost:8080/actuator/health/liveness
curl localhost:8080/actuator/health/readiness
curl localhost:8080/actuator/prometheus
```

## Lab simulation controls

These endpoints exist only with `SPRING_PROFILES_ACTIVE=lab`. Readiness/liveness state affects corresponding health groups; payment errors return a normal payment response with status `ERROR`.

```sh
curl -X POST localhost:8080/api/v1/admin/readiness/down
curl -X POST localhost:8080/api/v1/admin/readiness/up
curl -X POST localhost:8080/api/v1/admin/liveness/down
curl -X POST localhost:8080/api/v1/admin/liveness/up
curl -X POST localhost:8080/api/v1/admin/delay -H 'Content-Type: application/json' -d '{"delayMs":500}'
curl -X POST localhost:8080/api/v1/admin/error-rate -H 'Content-Type: application/json' -d '{"errorRate":25}'
curl -X POST localhost:8080/api/v1/admin/reset
```

Delay accepts 0–30000 milliseconds; error rate accepts 0–100 percent. Reset restores startup values for delay and error rate and marks both probes healthy.

## Configuration

| Environment variable | Default | Description |
|---|---:|---|
| `SERVER_PORT` | `8080` | HTTP port |
| `APP_VERSION` | `3.0.0` | Version returned by API |
| `INSTANCE_ID` | container `HOSTNAME`, else `local-instance` | Instance identifier |
| `PAYMENT_DELAY_MS` | `0` | Startup simulation delay (0–30000) |
| `PAYMENT_ERROR_RATE` | `0` | Startup simulated error percentage (0–100) |
| `SPRING_PROFILES_ACTIVE` | unset | Set to `lab` to enable controls |
| `SHUTDOWN_TIMEOUT` | `30s` | Grace period for in-flight requests |

HTTP server requests and payment processing are measured with Micrometer; payment counters use only bounded status labels. JVM and HTTP server metrics are available at `/actuator/prometheus`. Logs include instance identity and payment processing outcomes.

## Known limitations

No database, authentication, payment provider integration, or cross-instance coordination is included. Each replica has independent state and simulation controls. Simulated failures are payment statuses, not HTTP failures. Treat this service as an orchestration lab, not a payment system.
