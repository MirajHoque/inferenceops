# InferenceOps

Self-hosted LLM gateway platform on Azure Kubernetes Service, fully provisioned with Terraform.
LiteLLM routes requests to the Gemini API and automatically falls back to a local Ollama model.
Secrets come from Key Vault via Workload Identity, CI/CD runs on GitHub Actions with OIDC (no stored
cloud credentials), and Grafana, Loki and Prometheus provide observability.

> **Status:** work in progress, built in phases.

---

## Table of contents

- [Overview](#overview)
- [Architecture](#architecture)
- [Tech stack](#tech-stack)
- [Repository structure](#repository-structure)
- [Getting started](#getting-started)
- [Demo](#demo)
- [Design decisions](#design-decisions)

---

## Overview

InferenceOps puts a single OpenAI-compatible API in front of multiple LLM backends:

- **Primary:** Google Gemini API (hosted, fast, free tier).
- **Fallback:** Ollama running **Qwen2.5 0.5B** on CPU inside the cluster. If Gemini errors or
  hits a rate limit, requests keep working.

Clients include **Open WebUI** (chat UI) and a **Go todo app** whose AI agent creates, lists,
completes and deletes todos through tool calls. Everything runs on a
single-node AKS cluster sized for a small budget (4 vCPU, CPU-only inference), and the whole
environment can be destroyed and recreated with Terraform.

## Architecture

> Preliminary diagram. It will be finalized in the **Polish** phase.

```mermaid
flowchart LR
    user([User]) --> ingress[Envoy Gateway]
    subgraph AKS["AKS (1 node, B-series)"]
        ingress --> webui[Open WebUI]
        ingress --> agent[Todo app + agent]
        webui --> litellm[LiteLLM gateway]
        agent --> litellm
        litellm -->|fallback| ollama[Ollama<br/>Qwen2.5 0.5B]
        obs[Alloy · Loki · Prometheus · Grafana]
    end
    litellm -->|primary| gemini[(Gemini API)]
    kv[(Azure Key Vault)] -. Workload Identity + CSI .-> litellm
    kv -. Workload Identity + CSI .-> webui
    kv -. Workload Identity + CSI .-> agent
    webui --> pg
    acr[(Azure Container Registry)] -. images .-> AKS
    agent -.-> pg[(PostgreSQL Flexible Server<br/>pgvector)]
    gha[GitHub Actions] -. OIDC .-> azure[[Azure]]
```

## Tech stack

| Area | Tools |
|------|-------|
| Cloud | Azure (AKS, ACR, Key Vault, PostgreSQL Flexible Server, VNet) |
| Infrastructure as Code | Terraform (azurerm), remote state in Azure Storage |
| Kubernetes packaging | Helm |
| Ingress | Envoy Gateway (Kubernetes Gateway API) |
| LLM gateway | LiteLLM |
| Models | Gemini API (primary), Ollama + Qwen2.5 0.5B (CPU fallback) |
| UI / clients | Open WebUI, Go agent |
| Identity & secrets | Entra ID Workload Identity, Key Vault CSI driver, GitHub OIDC federation |
| CI/CD | GitHub Actions |
| Observability | Grafana Alloy, Loki, Prometheus, Grafana |
| Load testing | k6 |
| Quality gates | terraform fmt/validate, TFLint |

## Repository structure

```
inferenceops/
├── terraform/
│   ├── bootstrap/              # remote state backend (local state, never destroyed)
│   ├── modules/                # network, aks, acr, keyvault, postgres
│   └── environments/
│       └── dev/                # composes modules, azurerm remote backend
├── helm/                       # envoy-gateway, litellm, ollama, open-webui, agent, observability
├── apps/
│   └── agent/                  # Go agent + Dockerfile
├── loadtest/                   # k6 scripts
├── .github/workflows/          # terraform.yml, app.yml
├── docs/                       # diagrams, screenshots, runbook
└── README.md
```

## Getting started

### Prerequisites

| Tool | Purpose |
|------|---------|
| [Terraform](https://developer.hashicorp.com/terraform/install) ≥ 1.9 | Infrastructure |
| [Azure CLI](https://learn.microsoft.com/cli/azure/install-azure-cli) | Authentication, checks |
| [TFLint](https://github.com/terraform-linters/tflint) | Terraform linting |
| [GitHub CLI](https://cli.github.com/) | Setting repository secrets and variables for CI |
| [kubelogin](https://azure.github.io/kubelogin/) | Entra ID sign-in for kubectl (`az aks install-cli` installs it) |
| [kubectl](https://kubernetes.io/docs/tasks/tools/) and [Helm](https://helm.sh/docs/intro/install/) | Cluster access and deployments |
| [Go](https://go.dev/dl/) and [Docker](https://docs.docker.com/get-docker/) | Building and testing the todo app locally (optional, CI builds it) |

### Local quality checks

```sh
terraform fmt -recursive -check terraform   # formatting
terraform -chdir=<dir> init -backend=false  # then, per Terraform directory:
terraform -chdir=<dir> validate
tflint --chdir=<dir>                        # linting (default rules)
```

### Provisioning

All resources are deployed to **`koreacentral`**, a region where AKS, x86 B-series VMs, the
PostgreSQL Burstable tier and the Gemini API are all available.

Sign in first:

```sh
az login
az account show --query '{name:name, id:id}' -o table
```

#### 1. Bootstrap the remote state backend and CI identity (once)

`terraform/bootstrap` creates the storage that holds Terraform state for every environment and the
identity GitHub Actions uses to sign in to Azure. It is applied once, keeps its own state locally,
and is **never destroyed** with the environments.

```sh
cd terraform/bootstrap
cp terraform.tfvars.example terraform.tfvars   # set subscription_id, storage_account_name, github_*

# GitHub OIDC token subjects include the numeric owner and repository IDs
gh api repos/<owner>/<repo> --jq '"github_owner_id = \(.owner.id)\ngithub_repository_id = \(.id)"'

# Storage account names are globally unique: check yours is free
az storage account check-name --name <storage_account_name> --query nameAvailable

terraform init
terraform plan -out=tfplan
terraform apply tfplan
terraform output
```

Each environment points at this storage in the `backend` block of its `backend.tf`, with its own
`key`:

```hcl
terraform {
  backend "azurerm" {
    resource_group_name  = "rg-inferenceops-tfstate"
    storage_account_name = "stinferenceopstfstate"
    container_name       = "tfstate"
    key                  = "dev/terraform.tfstate"
    use_azuread_auth     = true
  }
}
```

Encryption at rest is always on in Azure Storage, and the backend locks state with a blob lease, so
no extra settings are needed for either.

It creates:

| Resource | Name | Notes |
|----------|------|-------|
| Resource group | `rg-inferenceops-tfstate` | `CanNotDelete` lock |
| Storage account | `stinferenceopstfstate` (set in `terraform.tfvars`) | Standard LRS, TLS 1.2, HTTPS only, no public blobs, shared keys disabled, infrastructure encryption |
| Blob settings | | Versioning, 14-day soft delete for blobs and containers, old versions expire after 90 days |
| Blob container | `tfstate` | Private |
| Role assignment | Storage Blob Data Contributor | For the identity that ran the apply, so Terraform can use Entra ID auth |
| App registration + service principal | `app-inferenceops-github-actions` | Identity for GitHub Actions; no client secret |
| Federated credentials | `github-pull-request`, `github-main-branch`, `github-environment` | Trust GitHub OIDC tokens for pull requests, pushes to `main` and the `dev` environment of this repository only |
| Role assignments (CI) | Contributor, Role Based Access Control Administrator (conditional), Storage Blob Data Contributor | The RBAC administrator role is restricted by a condition to the five roles dev assigns |

Keep `terraform/bootstrap/terraform.tfstate` safe (it is git-ignored). If it is lost, the backend
keeps working; the bootstrap resources just need to be re-imported before they can be changed with
Terraform.

#### 2. Dev environment

`terraform/environments/dev` composes the reusable modules in `terraform/modules` and stores its
state in the bootstrap backend (`key = "dev/terraform.tfstate"`).

```sh
cd terraform/environments/dev
cp terraform.tfvars.example terraform.tfvars   # set subscription_id, name_suffix, admin_object_ids

terraform init
terraform plan -out=tfplan
terraform apply tfplan                         # ~10-15 minutes, mostly AKS and PostgreSQL

# Connect to the cluster with your Entra ID login
$(terraform output -raw aks_get_credentials)
kubelogin convert-kubeconfig -l azurecli
kubectl get nodes
```

It creates:

| Resource | Name | Notes |
|----------|------|-------|
| Resource group | `rg-inferenceops-dev` | AKS node resources go to `rg-inferenceops-dev-aks-nodes` |
| Virtual network | `vnet-inferenceops-dev` (`10.10.0.0/16`) | `snet-aks` (`10.10.0.0/24`), `snet-postgres` (`10.10.1.0/28`, delegated) |
| AKS | `aks-inferenceops-dev` | Free tier, 1 × `Standard_B2s_v2`, Azure CNI Overlay, Entra ID + Azure RBAC, local accounts disabled, OIDC issuer, Workload Identity, Key Vault CSI driver, automatic patch upgrades |
| Container registry | `acrinferenceopsdev<suffix>` | Basic, admin user disabled, `AcrPull` for the AKS kubelet identity |
| Key Vault | `kv-inferenceops-dev-<suffix>` | RBAC authorization, 7-day soft delete, purged on destroy |
| PostgreSQL Flexible Server | `psql-inferenceops-dev-<suffix>` | PostgreSQL 16, `B_Standard_B2ats_v2`, 32 GB, private access only, `azure.extensions = VECTOR`, database `inferenceops` |
| Private DNS zone | `<server>.private.postgres.database.azure.com` | Linked to the VNet |
| Key Vault secrets | `postgres-admin-password`, `litellm-master-key`, `open-webui-secret-key`, `agent-jwt-secret` | Generated by Terraform, never written to files. `gemini-api-key` is added by hand (see Gateway) |
| Managed identities | `id-inferenceops-dev-litellm`, `id-inferenceops-dev-open-webui`, `id-inferenceops-dev-agent` | Federated with the AKS OIDC issuer for one service account each in namespace `llm`, `Key Vault Secrets User` |
| PostgreSQL databases | `openwebui`, `todo` | Open WebUI users, chats and pgvector embeddings; todo app users and todos |

Tear down and recreate at any time:

```sh
terraform destroy
terraform apply
```

#### 3. CI/CD with GitHub Actions

[`.github/workflows/terraform.yml`](.github/workflows/terraform.yml) runs on changes under
`terraform/**`:

| Trigger | Jobs |
|---------|------|
| Pull request to `main` | `validate` (fmt, validate, TFLint) → `plan` (after approval), posted as a PR comment |
| Push to `main` (merge) | `validate` → `plan` → `apply`, each Azure job after approval in the `dev` environment |
| Manual (`workflow_dispatch`) | Same as a push, from `main` |

One-time setup after applying bootstrap. First, in the repository on GitHub:
**Settings → Environments → New environment → `dev`**, enable **Required reviewers** and add
yourself. Leave deployment branches unrestricted so pull requests can use the environment. Then store
the secrets and the variable in that environment:

```sh
# Values from the bootstrap outputs
cd terraform/bootstrap
CLIENT_ID=$(terraform output -raw github_actions_client_id)
TENANT_ID=$(terraform output -raw tenant_id)
CI_OBJECT_ID=$(terraform output -raw github_actions_object_id)
SUBSCRIPTION_ID=$(az account show --query id -o tsv)
MY_OBJECT_ID=$(az ad signed-in-user show --query id -o tsv)

# Environment secrets and variables (not credentials: OIDC needs no client secret)
gh secret set AZURE_CLIENT_ID       --env dev --body "$CLIENT_ID"
gh secret set AZURE_TENANT_ID       --env dev --body "$TENANT_ID"
gh secret set AZURE_SUBSCRIPTION_ID --env dev --body "$SUBSCRIPTION_ID"
gh secret set TF_ADMIN_OBJECT_IDS   --env dev --body "[\"$MY_OBJECT_ID\",\"$CI_OBJECT_ID\"]"
gh variable set TF_NAME_SUFFIX      --env dev --body "<your name_suffix>"
```

The plan and apply jobs both run in the `dev` environment and pause until a reviewer approves them.

[`.github/workflows/app.yml`](.github/workflows/app.yml) builds and deploys the todo app on changes
under `apps/**` and `helm/agent/**`:

| Trigger | Jobs |
|---------|------|
| Pull request to `main` | `build`: gofmt, `go vet`, `go test`, `helm lint`, Docker build (no push) |
| Push to `main` (merge) | `build` → `deploy` (after approval): push the image to ACR tagged with the commit SHA, `helm upgrade` the agent chart |
| Manual (`workflow_dispatch`) | Same as a push, from `main` |

`deploy` uses the same OIDC identity and `dev` environment as Terraform. It looks up the ACR, Key
Vault, PostgreSQL and identity names from Azure, and skips the push and deploy when the dev
environment is not running. When one merge changes both Terraform and the app, both workflows start
together: `deploy` waits up to 20 minutes for the Terraform apply to create the agent identity and
its JWT secret before it deploys.

#### 4. Gateway (Helm)

Four wrapper charts in [`helm/`](helm) pin the upstream charts and add the InferenceOps pieces
(Key Vault `SecretProviderClass`, service accounts, Gateway resources):

| Chart | Namespace | What it runs |
|-------|-----------|--------------|
| `envoy-gateway` | `envoy-gateway-system` | Envoy Gateway controller, `GatewayClass`, public `Gateway` (port 80: Open WebUI, port 8080: todo app) on an Azure load balancer restricted to your IP |
| `ollama` | `llm` | Ollama with `qwen2.5:0.5b` pulled on start, 5 GiB disk for models |
| `litellm` | `llm` | LiteLLM: `gemini-flash` (Gemini API) with fallback to `qwen2.5-0.5b` (Ollama) |
| `open-webui` | `llm` | Open WebUI on PostgreSQL + pgvector, exposed through the Gateway, talks only to LiteLLM |

After `terraform apply` in `environments/dev`, from the repository root:

```sh
TF="terraform -chdir=terraform/environments/dev"
eval "$($TF output -raw aks_get_credentials)"
RG=$($TF output -raw resource_group_name)
KV=$($TF output -raw key_vault_name)
TENANT=$($TF output -raw tenant_id)
PG_HOST=$($TF output -raw postgres_fqdn)
PG_USER=$($TF output -raw postgres_administrator_login)
LITELLM_ID=$(az identity show -g "$RG" -n id-inferenceops-dev-litellm --query clientId -o tsv)
WEBUI_ID=$(az identity show -g "$RG" -n id-inferenceops-dev-open-webui --query clientId -o tsv)
MY_IP=$(curl -s https://api.ipify.org)

# Gemini API key into Key Vault (Key Vault is recreated with the environment)
read -rsp "Gemini API key: " GEMINI_API_KEY; echo
curl -s -H "x-goog-api-key: $GEMINI_API_KEY" \
  https://generativelanguage.googleapis.com/v1beta/models | grep '"name"'   # models the key can use
az keyvault secret set --vault-name "$KV" --name gemini-api-key --value "$GEMINI_API_KEY" -o none
unset GEMINI_API_KEY

helm repo add otwld https://helm.otwld.com
helm repo add open-webui https://helm.openwebui.com
for chart in envoy-gateway ollama litellm open-webui; do helm dependency build "helm/$chart"; done

helm upgrade --install envoy-gateway helm/envoy-gateway -n envoy-gateway-system --create-namespace \
  --set "allowedSourceRanges={$MY_IP/32}" --wait
helm upgrade --install ollama helm/ollama -n llm --create-namespace --wait --timeout 10m
helm upgrade --install litellm helm/litellm -n llm --wait \
  --set azure.tenantId="$TENANT" --set azure.keyVaultName="$KV" --set azure.clientId="$LITELLM_ID"
helm upgrade --install open-webui helm/open-webui -n llm --wait --timeout 10m \
  --set azure.tenantId="$TENANT" --set azure.keyVaultName="$KV" --set azure.clientId="$WEBUI_ID" \
  --set postgres.host="$PG_HOST" --set postgres.user="$PG_USER"

# Public address of the Gateway
kubectl -n envoy-gateway-system get gateway public -o jsonpath='{.status.addresses[0].value}'; echo
```

If the Gateway address times out, your ISP may send traffic from several addresses (compare
`curl https://api.ipify.org` with `curl http://ifconfig.me/ip`); allow its range instead, for
example `--set "allowedSourceRanges={203.0.113.0/24}"`. If the model list does not include
`gemini-3.5-flash-lite`, change `model:` of `gemini-flash` in
[`helm/litellm/values.yaml`](helm/litellm/values.yaml) to one it does include. Open
`http://<gateway-address>` and create the first account right away: it becomes the Open WebUI admin.
Everything in the cluster is removed with `terraform destroy`.

#### 5. Todo app with AI agent

[`apps/agent`](apps/agent) is a Go web app (chi, pgx, JWT auth, server-rendered pages) where users
manage todos by hand or by chatting with an agent. The agent sends the conversation and four tools
(`create_todo`, `list_todos`, `complete_todo`, `delete_todo`) to LiteLLM's Anthropic-compatible
`/v1/messages` endpoint, runs the tool calls against PostgreSQL and loops until the model gives a
final answer. Migrations and HTML templates are embedded in a static binary that runs as non-root
on a distroless image.

[`helm/agent`](helm/agent) deploys it to namespace `llm` with its own workload identity, the
database password, LiteLLM key and JWT secret from Key Vault, a read-only root filesystem and an
HTTPRoute on Gateway port 8080.

Normally `app.yml` deploys it on merge to `main`. For a manual first deploy, from the repository root
with the Gateway already installed:

```sh
TF="terraform -chdir=terraform/environments/dev"
RG=$($TF output -raw resource_group_name)
ACR=$($TF output -raw acr_login_server)
TAG=$(git rev-parse --short HEAD)

az acr login --name "${ACR%%.*}"
docker build -t "$ACR/agent:$TAG" apps/agent
docker push "$ACR/agent:$TAG"

helm upgrade --install agent helm/agent -n llm --wait \
  --set image.repository="$ACR/agent" --set image.tag="$TAG" \
  --set azure.tenantId="$($TF output -raw tenant_id)" \
  --set azure.keyVaultName="$($TF output -raw key_vault_name)" \
  --set azure.clientId="$(az identity show -g "$RG" -n id-inferenceops-dev-agent --query clientId -o tsv)" \
  --set postgres.host="$($TF output -raw postgres_fqdn)" \
  --set postgres.user="$($TF output -raw postgres_administrator_login)"
```

Open `http://<gateway-address>:8080`, register and log in.

Run it locally against any PostgreSQL and LLM gateway:

```sh
cd apps/agent
export DATABASE_URL="postgres://user:password@localhost:5432/todo?sslmode=disable"
export JWT_SECRET="$(openssl rand -hex 32)"
export LLM_BASE_URL="http://localhost:4000" LLM_API_KEY="<litellm-master-key>" ENV=development
go run ./cmd/server
```

## Demo

### Chat and failover (Gateway)

In Open WebUI, pick `gemini-flash` and send a message. To show the failover, call LiteLLM directly
and then break the Gemini route:

```sh
KV=$(terraform -chdir=terraform/environments/dev output -raw key_vault_name)
MASTER_KEY=$(az keyvault secret show --vault-name "$KV" --name litellm-master-key --query value -o tsv)
ask() {
  curl -s -m 120 localhost:4000/v1/chat/completions -H "Authorization: Bearer $MASTER_KEY" \
    -H "Content-Type: application/json" \
    -d '{"model":"gemini-flash","messages":[{"role":"user","content":"Say hi in five words"}]}'
  echo
}

kubectl -n llm port-forward svc/litellm 4000:4000 &
sleep 8; ask                                          # "model" is a Gemini model
kill %1

# Simulate a Gemini outage: an invalid key overrides the one from Key Vault
kubectl -n llm set env deploy/litellm GEMINI_API_KEY=invalid
kubectl -n llm rollout status deploy/litellm
kubectl -n llm port-forward svc/litellm 4000:4000 &
sleep 8; ask                                          # "model" is qwen2.5, served by Ollama
kill %1

# Restore Gemini
kubectl -n llm set env deploy/litellm GEMINI_API_KEY-
```

The same happens in Open WebUI: during the outage, `gemini-flash` answers with Qwen2.5.

### Todo agent (Agent)

At `http://<gateway-address>:8080`, register, log in and chat with the agent:

- "Add buy milk with high priority, and call the plumber tomorrow" creates two todos.
- "What do I still have to do?" lists them.
- "I bought the milk" marks it done; "remove the plumber one" deletes it.

The todo list on the same page updates with every tool call. Each change merged to `apps/**` builds a
new image tagged with the commit SHA and rolls it out:

```sh
az acr repository show-tags -n <acr-name> --repository agent -o table
kubectl -n llm get pods -l app.kubernetes.io/name=agent -o jsonpath='{.items[0].spec.containers[0].image}'; echo
```

_The Insight phase adds a Grafana dashboard under k6 load._

## Design decisions

- **Phased delivery.** The project is built in small, reviewable phases, each with its own
  definition of done.
- **Quality gates.** `terraform fmt`, `terraform validate` and TFLint can run locally and run in CI
  on every pull request.
- **No secrets in git.** `.gitignore` excludes state, `*.tfvars`, backend configs and saved plans;
  only `*.example` files are committed.
- **Provider lock file is committed** (`.terraform.lock.hcl`) so local runs and CI use the same
  provider versions.

### Remote state (Bootstrap)

- **Bootstrap uses local state.** Its job is to create the remote backend, so it cannot store its
  state there before the backend exists (a chicken-and-egg problem). It is small, rarely changes,
  and its local state file can be rebuilt with `terraform import` if needed.
- **Bootstrap is never destroyed with the environments.** The dev environment is destroyed and
  recreated often to save cost; its state must survive that. Keeping the backend in its own
  resource group, with its own lifecycle, means `terraform destroy` in `environments/dev` can
  never delete the state it depends on. A `CanNotDelete` lock and `prevent_destroy` add two more
  guards against accidents.
- **Entra ID instead of storage keys.** Shared-key access is disabled on the storage account;
  Terraform authenticates with your Azure login (`use_azuread_auth = true`) and access is granted by
  RBAC. There is no long-lived secret to leak, and GitHub Actions will use the same model with
  OIDC.
- **Versioning plus soft delete.** Every state write keeps the previous version, and deleted blobs
  or containers can be recovered for 14 days, so a corrupted or deleted state file can be restored.
- **Fixed, explicit storage account name.** The name is set in `terraform.tfvars` rather than
  generated, so each environment can write its backend settings directly in its `backend` block,
  with no generated config files. Storage account names are global across Azure, so the name is
  checked with `az storage account check-name` first. The name is not a secret: access requires an
  Entra ID login with the right role.

### Foundation

- **Reusable modules, thin environment.** Each module (`network`, `aks`, `acr`, `keyvault`,
  `postgres`) owns one concern and exposes IDs as outputs. The dev environment only composes them,
  sets names and tags, and wires them together with role assignments. A second environment would
  be a new folder with different variables, not copied resources.
- **Consistent naming.** `<type>-<project>-<environment>` (for example `aks-inferenceops-dev`),
  based on the Azure abbreviations. Names that must be globally unique (ACR, Key Vault, PostgreSQL)
  add a short fixed suffix from `terraform.tfvars`, so they stay the same after destroy and
  re-apply and the ACR address never changes.
- **Identity everywhere, no shared secrets.** kubectl signs in with Entra ID and permissions come
  from Azure RBAC (local accounts are disabled). Nodes pull from ACR with their managed identity
  (`AcrPull`, ACR admin user off). Pods will reach Key Vault through Workload Identity.
- **Private database.** PostgreSQL has no public endpoint: it lives in a delegated subnet and
  resolves through a private DNS zone, so only workloads inside the VNet can reach it. Its admin
  password is generated by Terraform and stored only in Key Vault.
- **Azure CNI Overlay.** Pods get IPs from a private overlay range instead of the VNet, so the node
  subnet stays small and the network scales without re-planning address space.
- **Sized for one small node.** A single `Standard_B2s_v2` (2 vCPU, 8 GB) on the AKS Free tier keeps
  the hourly cost low. The VM size is a variable; the node pool can be resized in place thanks to
  `temporary_name_for_rotation`.
- **Built to be destroyed.** No resource in dev blocks `terraform destroy`: Key Vault is purged on
  destroy (no purge protection in dev), and nothing depends on state outside the environment.
- **Handling RBAC propagation.** New role assignments take a short time to apply, so the Key Vault
  secret waits 60 seconds after its role assignment (`time_sleep`) instead of failing the first
  apply.

### CI/CD (Pipeline)

- **OIDC federation, no stored credentials.** GitHub Actions exchanges its short-lived OIDC token for
  an Entra ID token. The federated credentials match GitHub's subject format, which includes the
  numeric owner and repository IDs, and only trust this repository's pull requests, pushes to
  `main` and the `dev` environment, so a workflow in any other repository or branch cannot sign in.
  The GitHub secrets hold only IDs, which are kept as secrets so they are masked in public logs.
- **Environment-scoped secrets.** Secrets and variables live in the `dev` environment, not at
  repository level, so only jobs that run in that environment (and pass its approval) can read them.
- **Constrained role assignment rights.** Dev creates role assignments (AcrPull, Key Vault access,
  cluster admin), so CI needs to assign roles. Instead of Owner or User Access Administrator, CI gets
  Role Based Access Control Administrator with a condition that only allows those five roles.
- **Human approval before Azure access.** Plan and apply both run in the `dev` environment and wait
  until a reviewer approves, on pull requests and after merging to `main`. Apply is skipped when the
  plan has no changes.
- **No plan artifact.** A saved plan contains secret values (such as the generated PostgreSQL
  password), and artifacts of a public repository can be downloaded, so the apply job re-plans from
  the same commit instead of reusing the PR's plan file.
- **Stable admin role assignments.** Dev grants cluster admin and Key Vault access to an explicit
  `admin_object_ids` list (you and the CI identity) instead of "whoever runs Terraform", so local
  and CI runs produce the same plan.
- **Plan comment hygiene.** The PR comment is updated in place on each push (one comment per PR),
  and subscription, tenant and client IDs are replaced with `***` before posting.
- **Serialized runs.** A concurrency group ensures only one Terraform run touches dev at a time, and
  a running apply is never cancelled.

### Gateway

- **Wrapper charts around upstream charts.** Each folder in `helm/` depends on a pinned upstream
  chart (`Chart.lock` committed) and adds only what this platform needs, so upgrades are a version
  bump and the custom parts stay small and readable.
- **Secrets from Key Vault, not Kubernetes manifests.** LiteLLM and Open WebUI each have their own
  user-assigned identity, federated with the AKS OIDC issuer for exactly one service account. The
  Key Vault CSI driver reads the secrets with that identity and syncs them into a Kubernetes secret
  that the pod reads as environment variables. No secret value appears in Helm values or in git.
- **Gemini key outside Terraform.** The key is set with `az keyvault secret set` after each apply,
  so it never lands in Terraform state or GitHub. Generated secrets (LiteLLM master key, Open WebUI
  session key, PostgreSQL password) are created by Terraform and stored in Key Vault.
- **LiteLLM as the only model endpoint.** Open WebUI uses LiteLLM's OpenAI-compatible API and the
  todo agent its Anthropic-compatible `/v1/messages` API. Routing, retries and the Gemini → Ollama
  fallback live in one config file. LiteLLM runs without a database, authenticated by its master key.
- **Envoy Gateway with the Gateway API.** The community ingress-nginx project is retired, so ingress
  uses the Kubernetes Gateway API. Open WebUI (port 80) and the todo app (port 8080) get routes;
  LiteLLM and Ollama stay internal. The load balancer accepts only the CIDRs in
  `allowedSourceRanges` (enforced by the Azure network security group).
- **Open WebUI on PostgreSQL with pgvector.** Users, chats and document embeddings go to a dedicated
  `openwebui` database on the existing Flexible Server, instead of SQLite on a pod disk.
- **Sized for one 2 vCPU / 8 GB node.** Ollama allows one loaded model and one request at a time and
  keeps the model in memory for 24 hours. All workloads have memory limits and small CPU requests,
  and the optional Redis, Pipelines and bundled Ollama of the Open WebUI chart are disabled.

### Agent

- **An existing app, adapted rather than rewritten.** The todo app already had a clean layout
  (`cmd/`, `internal/`, embedded migrations and templates), graceful shutdown and separate liveness
  and readiness endpoints. The only code change is the LLM client: OpenRouter was replaced by a
  configurable `LLM_BASE_URL`, so the agent talks to LiteLLM in the same Anthropic Messages format
  and gets the Gemini → Ollama fallback for free.
- **The model decides, Go executes.** Tool calls only reach repository methods scoped to the
  logged-in user, so the model can never touch another user's todos.
- **Small, non-root image.** Multi-stage build with pinned base image versions, a static binary
  (`CGO_ENABLED=0`, `-trimpath`, stripped), and `distroless/static:nonroot` at runtime: no shell, no
  package manager, UID 65532. The pod adds a read-only root filesystem, no privilege escalation,
  all capabilities dropped and the `RuntimeDefault` seccomp profile.
- **Database URL without a secret in values.** The pod gets the PostgreSQL password from Key Vault
  and Kubernetes builds `DATABASE_URL` from it with `$(DATABASE_PASSWORD)` expansion, so the app
  keeps its single `DATABASE_URL` setting.
- **Own port on the Gateway.** The app uses absolute paths (`/`, `/todos`, `/api/v1/...`) and Open
  WebUI owns `/` on port 80, so the todo app gets its own listener on 8080 instead of a path prefix
  that would need app changes.
- **Immutable image tags.** Images are tagged with the commit SHA and deployed by that tag, so every
  running pod traces back to one commit. PR builds compile and build the image without pushing.
- **Deploy only when dev exists.** The dev environment is destroyed between sessions, so `deploy`
  checks for the cluster first and skips with a notice instead of failing.

_More decisions are added in each phase._
