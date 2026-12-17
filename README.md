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

Clients include **Open WebUI** (chat UI) and a custom **Go AI agent**. Everything runs on a
single-node AKS cluster sized for a small budget (4 vCPU, CPU-only inference), and the whole
environment can be destroyed and recreated with Terraform.

## Architecture

> Preliminary diagram. It will be finalized in the **Polish** phase.

```mermaid
flowchart LR
    user([User]) --> ingress[Ingress controller]
    subgraph AKS["AKS (1 node, B-series)"]
        ingress --> webui[Open WebUI]
        ingress --> agent[Go agent]
        webui --> litellm[LiteLLM gateway]
        agent --> litellm
        litellm -->|fallback| ollama[Ollama<br/>Qwen2.5 0.5B]
        obs[Alloy · Loki · Prometheus · Grafana]
    end
    litellm -->|primary| gemini[(Gemini API)]
    kv[(Azure Key Vault)] -. Workload Identity + CSI .-> litellm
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
├── helm/                       # litellm, ollama, open-webui, agent, observability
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
| [kubelogin](https://azure.github.io/kubelogin/) | Entra ID sign-in for kubectl (`az aks install-cli` installs it) |
| [kubectl](https://kubernetes.io/docs/tasks/tools/) and [Helm](https://helm.sh/docs/intro/install/) | Cluster access and deployments |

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

#### 1. Bootstrap the remote state backend (once)

`terraform/bootstrap` creates the storage that holds Terraform state for every environment. It is
applied once, keeps its own state locally, and is **never destroyed** with the environments.

```sh
cd terraform/bootstrap
cp terraform.tfvars.example terraform.tfvars   # set subscription_id and storage_account_name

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

Keep `terraform/bootstrap/terraform.tfstate` safe (it is git-ignored). If it is lost, the backend
keeps working; the bootstrap resources just need to be re-imported before they can be changed with
Terraform.

#### 2. Dev environment

`terraform/environments/dev` composes the reusable modules in `terraform/modules` and stores its
state in the bootstrap backend (`key = "dev/terraform.tfstate"`).

```sh
cd terraform/environments/dev
cp terraform.tfvars.example terraform.tfvars   # set subscription_id and name_suffix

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
| Key Vault secret | `postgres-admin-password` | Generated by Terraform, never written to files |

Tear down and recreate at any time:

```sh
terraform destroy
terraform apply
```

## Demo

_Added in the **Gateway**, **Agent** and **Insight** phases: chat in Open WebUI, Gemini → Ollama
failover, Grafana dashboard under k6 load._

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

_More decisions are added in each phase._
