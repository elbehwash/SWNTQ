# Running SWNTQ on Kubernetes

Everything needed to run SWNTQ on Kubernetes: on a laptop, in staging, and in production on SWNTQ's own servers.
The plan behind it (hosting, sizing, security, disaster recovery, costs) is the
[production plan](https://claude.ai/artifact/LJSXZfUp1nPg8ynjf4XZsr).

```
deploy/
  helm/swntq/                 one chart for every environment
    values.yaml               production-shaped defaults
    values-dev.yaml           local cluster: mock Egypt Post, throwaway secrets, small sizes
    values-staging.yaml       production shape at a smaller size
    values-prod.yaml          own servers, images by digest, external Valkey and Kafka
  images/backoffice-web/      Dockerfile + nginx config for the back office website
  local/                      local cluster scripts (kind, or k3s where kind cannot run)
backend/Dockerfile            backend image (distroless, non-root, read-only)
```

## What runs

| Piece | Kubernetes object | Notes |
| --- | --- | --- |
| API | Deployment `swntq-api` + HPA + PDB | Stateless, scales 3 to 40 pods on CPU; spread over racks; no scheduled jobs |
| Worker | Deployment `swntq-worker`, 1 replica, Recreate | Runs settlement and treasury jobs (`JOBS_ENABLED=true`), never two at once |
| Back office website | Deployment `swntq-web` (nginx, unprivileged) | Same origin as its API calls (`/v1` routed to the API), strict CSP |
| Postgres | CloudNativePG `Cluster` `swntq-pg`, 3 instances | Synchronous replica (`dataDurability: required`): no committed payment is lost on failover. PgBouncer `Pooler` in staging/prod |
| Valkey (Redis) | StatefulSet in dev/staging; external HA in prod | Idempotency keys, rate limits, sessions (wired in step 2) |
| Kafka | KRaft StatefulSet in dev/staging; Strimzi in prod | Events via the outbox (wired in step 2) |
| Entry | Gateway API `Gateway` + `HTTPRoute` on Envoy Gateway | Only `/v1/...` is routable; actuator and Egypt Post partner API are not. Per-IP rate limit, no retries on payments, TLS 1.3 only |

Security defaults in every environment: namespace enforces Pod Security `restricted`; every pod runs as non-root with
a read-only root filesystem, no capabilities, seccomp on, no service-account token; default-deny network policies
with one rule per allowed flow; health and metrics on a separate port (8081) that the gateway never routes to.

## Run it locally

```bash
deploy/local/up.sh                    # builds images, creates a kind cluster, installs Envoy Gateway + CloudNativePG, deploys SWNTQ
deploy/local/smoke.sh                 # sign-in through the gateway, plus checks that internal endpoints are closed
deploy/local/netpol-check.sh          # proves other namespaces cannot reach the database, API, Valkey or Kafka
deploy/local/down.sh
```

Where Docker-in-Docker is not allowed (some VMs and sandboxes), use k3s: see [local/k3s.md](local/k3s.md).

### Verified on 13 Dec 2026 (k3s v1.34.3, single node)

- All pods running: API x2, worker, website x2, Postgres x3 (healthy, synchronous replication), Kafka, Valkey.
- `smoke.sh`: 9 of 9 checks passed (OTP and sign-in through the gateway, 401 without a token, actuator 404,
  partner API 404, unknown host 404, website 200, website-origin API call reaches the API).
- Network policy check: from another namespace, Postgres, API, Valkey and Kafka were all blocked; the Kubernetes API
  (control) was reachable.
- Backend test suite: 14 of 14 passed after the Kubernetes changes.

## Environments

```bash
helm upgrade --install swntq deploy/helm/swntq -n swntq -f deploy/helm/swntq/values-staging.yaml
helm upgrade --install swntq deploy/helm/swntq -n swntq -f deploy/helm/swntq/values-prod.yaml \
  --set image.digest=sha256:... --set web.image.digest=sha256:...
```

Secrets are never in the chart outside dev: staging and prod read the `swntq-backend` Secret, which External Secrets
writes from Vault (step 4). The chart refuses `createDevSecret` when `global.environment=prod`.

## Still to come (build order in the plan)

2. Backend for high load: idempotency in Valkey, outbox to Kafka, read-replica routing, Egypt Post circuit breaker, ShedLock.
3. Postgres: backups and point-in-time recovery to object storage, restore test, migrations as a separate job with a DDL-only role.
4. Security: Istio ambient mTLS, Vault + External Secrets, HSM (PKCS#11), Kyverno (signed images only), audit log.
5. Monitoring: Prometheus, Grafana, Loki, Tempo, alerts and SLOs.
6. CI/CD and load tests: build, scan, sign, Argo CD, k6 with the TPS report.
