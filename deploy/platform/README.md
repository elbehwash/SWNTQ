# Platform files for the own-data-center install (Proxmox + RKE2)

Used by the installation guide (Stages 4-5). Replace every example address and name with your own.

| File | What it sets up |
|---|---|
| `registries.yaml` | RKE2 nodes pull every image through the internal registry (Harbor proxy caches) |
| `haproxy.cfg` | Edge HAProxy: public 443 to the gateway (PROXY protocol), internal Kubernetes API |
| `storage.yaml` | Storage classes: `proxmox-ceph` (default) and `nvme-local` for Postgres |
| `metallb.yaml` | Fixed service addresses on the Kubernetes VLAN (BGP, or L2 commented) |
| `gateway.yaml` | Envoy Gateway class (LoadBalancer on a fixed MetalLB address) and the namespaces |
| `kafka.yaml` | Strimzi Kafka: 3 brokers in KRaft mode, 3 copies of every message |

Step-by-step installation guide (Claude Doc): https://claude.ai/artifact/57yAKeNdSS6JUKAkL6VYER
