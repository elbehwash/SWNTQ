# SWNTQ proof of concept on one machine

Everything on one computer (for example a Dell OptiPlex 5060 with 16-32 GB RAM and an SSD), Ubuntu Server 24.04,
single-node k3s. One copy of each service, Egypt Post simulated, plain HTTP, throwaway secrets: for demos and
testing only, never for real customers or money.

```bash
git clone -b claude/project-thread-ftctfa https://github.com/elbehwash/SWNTQ.git && cd SWNTQ
deploy/poc/install.sh
```

The script installs k3s, Helm, Docker, Java 21 and Flutter, builds the images, installs the gateway and database
operator, deploys the chart with `values-poc.yaml`, and runs four checks. It prints the back office address,
`http://office.<ip-with-dashes>.sslip.io/?view=office`, and the API address for the mobile apps.

Tested 13 Dec 2026 on a single-node k3s: all pods running, checks pass, the whole machine used about 2.4 GB of RAM.
Step-by-step guide (Claude Doc): see the link in the project's PoC thread message.
