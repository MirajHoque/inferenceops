# InferenceOps

Self-hosted LLM gateway platform on Azure Kubernetes Service, fully provisioned with Terraform.
LiteLLM routes requests to the Gemini API and automatically falls back to a local Ollama model.
Secrets come from Key Vault via Workload Identity, CI/CD runs on GitHub Actions with OIDC (no stored
cloud credentials), and Grafana, Loki and Prometheus provide observability.

> **Status:** work in progress, built in phases. See the [Roadmap](#roadmap).

---

## Table of contents

- [Overview](#overview)
- [Architecture](#architecture)
- [Tech stack](#tech-stack)
- [Repository structure](#repository-structure)
- [Getting started](#getting-started)
- [Demo](#demo)
- [Design decisions](#design-decisions)
- [Cost](#cost)
- [Production considerations](#production-considerations)
- [Roadmap](#roadmap)

---

## Overview

InferenceOps puts a single OpenAI-compatible API in front of multiple LLM backends:

- **Primary:** Google Gemini API (hosted, fast, free tier).
- **Fallback:** Ollama running **Qwen2.5 0.5B** on CPU inside the cluster. If Gemini errors or
  hits a rate limit, requests keep working.

Clients include **Open WebUI** (chat UI) and a custom **Go AI agent**. Everything runs on a
single-node AKS cluster that fits an Azure for Students subscription (4 vCPU, no GPU, $100 credit),
and the whole environment can be destroyed and recreated with Terraform.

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
| Cloud | Azure (AKS, ACR, Key Vault, PostgreSQL Flexible Server, VNet, Cost Management) |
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
| [kubectl](https://kubernetes.io/docs/tasks/tools/) and [Helm](https://helm.sh/docs/intro/install/) | Cluster access and deployments |

### Local quality checks

```sh
terraform fmt -recursive -check terraform   # formatting
terraform -chdir=<dir> init -backend=false  # then, per Terraform directory:
terraform -chdir=<dir> validate
tflint --chdir=<dir>                        # linting (default rules)
```

### Provisioning

_Added in the **Bootstrap** and **Foundation** phases._

## Demo

_Added in the **Gateway**, **Agent** and **Insight** phases: chat in Open WebUI, Gemini → Ollama
failover, Grafana dashboard under k6 load._

## Design decisions

- **Phased delivery.** The project is built in small, reviewable phases (see [Roadmap](#roadmap)),
  each with its own definition of done.
- **Quality gates.** `terraform fmt`, `terraform validate` and TFLint can run locally and run in CI
  on every pull request.
- **No secrets in git.** `.gitignore` excludes state, `*.tfvars`, backend configs and saved plans;
  only `*.example` files are committed.
- **Provider lock file is committed** (`.terraform.lock.hcl`) so local runs and CI use the same
  provider versions.

_More decisions are added in each phase._

## Cost

_Detailed breakdown added in the **Polish** phase._ Target: stay well within the $100 Azure for
Students credit by using the AKS Free tier, a single B-series node, the smallest burstable PostgreSQL
tier, a budget alert, and destroying the dev environment when it is not in use.

## Production considerations

_Added in the **Polish** phase._ Topics include multi-node and zone-redundant node pools, GPU node
pools, private cluster and private endpoints, GitOps with ArgoCD, HA PostgreSQL, and WAF/ingress
hardening.

## Roadmap

- [x] **Scaffold**: repository structure, README skeleton, .gitignore
- [ ] **Bootstrap**: remote state backend (Storage Account with versioning and soft delete)
- [ ] **Foundation**: Terraform modules (network, AKS, ACR, Key Vault, PostgreSQL) and dev environment
- [ ] **Pipeline**: GitHub OIDC federation and Terraform workflow (plan on PR, apply on main)
- [ ] **Gateway**: Ollama, LiteLLM (Gemini + fallback), Open WebUI, ingress
- [ ] **Agent**: Go agent container, Helm chart, app workflow
- [ ] **Insight**: Alloy, Loki, Prometheus, Grafana dashboard as code, k6 load test
- [ ] **Polish**: final docs, architecture diagram, runbook, repo-wide review
- [ ] **v2**: GitOps with ArgoCD
