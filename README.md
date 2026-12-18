# InferenceOps

[![terraform](https://github.com/MirajHoque/inferenceops/actions/workflows/terraform.yml/badge.svg)](https://github.com/MirajHoque/inferenceops/actions/workflows/terraform.yml)
[![app](https://github.com/MirajHoque/inferenceops/actions/workflows/app.yml/badge.svg)](https://github.com/MirajHoque/inferenceops/actions/workflows/app.yml)

A self-hosted LLM gateway platform on Azure Kubernetes Service, provisioned end to end with
Terraform.

LiteLLM exposes one API in front of two model backends: the **Gemini API** as primary and
**Ollama (Qwen2.5 0.5B)** on CPU inside the cluster as automatic fallback. Two clients use it:
**Open WebUI** for chat, and a **Go todo app** whose AI agent manages todos through tool calls.
Secrets live in Azure Key Vault and reach pods through Workload Identity.

## Highlights

- **Infrastructure as code:** reusable Terraform modules (network, AKS, ACR, Key Vault, PostgreSQL)
  composed by an environment, with remote state in Azure Storage.
- **Resilient model routing:** Gemini errors or rate limits fall back to the in-cluster model
  without any client change.
- **Private by default:** PostgreSQL has no public endpoint; the public Gateway accepts only allowed
  source IP ranges.

## Architecture

![InferenceOps architecture](assets/architecture.png)

Users reach Open WebUI and the todo app through Envoy Gateway on AKS. Both call LiteLLM, which sends
requests to the Gemini API and falls back to Ollama in the cluster. Data stays in a private
PostgreSQL server inside the VNet, and pods read their secrets from Key Vault with managed
identities. GitHub Actions signs in to Azure through Entra ID (OIDC) to apply Terraform, push images
to the Container Registry and deploy with Helm.

### Azure resources

The dev resource group after `terraform apply`:

![Resources in rg-inferenceops-dev](assets/azure-resources.png)

## Tech stack

| Area | Tools |
|------|-------|
| Cloud | Azure: AKS, ACR, Key Vault, PostgreSQL Flexible Server, VNet |
| Infrastructure as code | Terraform (azurerm, azuread), TFLint |
| Kubernetes | Helm, Envoy Gateway (Gateway API), Key Vault CSI driver |
| LLM | LiteLLM, Gemini API, Ollama |
| Applications | Open WebUI, Go (chi, pgx, JWT) |
| CI/CD | GitHub Actions with Azure OIDC federation |

## Repository structure

```
inferenceops/
├── terraform/
│   ├── bootstrap/          # remote state backend and GitHub Actions identity (applied once)
│   ├── modules/            # network, aks, acr, keyvault, postgres
│   └── environments/dev/   # composes the modules
├── helm/                   # envoy-gateway, ollama, litellm, open-webui, agent
├── apps/agent/             # Go todo app with AI agent + Dockerfile
├── assets/                # architecture diagram, screenshots
└── .github/workflows/      # terraform.yml, app.yml
```

## CI/CD

| Workflow | Pull request | Merge to `main` |
|----------|--------------|-----------------|
| [`terraform.yml`](.github/workflows/terraform.yml) (`terraform/**`) | fmt, validate, TFLint, plan posted as PR | plan → apply |
| [`app.yml`](.github/workflows/app.yml) (`apps/**`, `helm/agent/**`) | gofmt, vet, test, helm lint, image build | build → push to ACR (tag = commit SHA) → `helm upgrade` |


## Getting started

**Prerequisites:** Terraform ≥ 1.9, Azure CLI, kubectl + kubelogin, Helm,
GitHub CLI and a Gemini API key.

1. **Bootstrap (once).** In `terraform/bootstrap`, copy `terraform.tfvars.example` to
   `terraform.tfvars`, fill it in and run `terraform init && terraform apply`. This creates the state
   storage account and the GitHub Actions identity. It keeps local state.
2. **Connect GitHub.** Create a `dev` environment with required reviewers and add the secrets
   `AZURE_CLIENT_ID`, `AZURE_TENANT_ID`, `AZURE_SUBSCRIPTION_ID`, `TF_ADMIN_OBJECT_IDS` and the
   variable `TF_NAME_SUFFIX` (from the bootstrap outputs and your Entra ID object ID).
3. **Provision the environment.** In `terraform/environments/dev`, copy `terraform.tfvars.example`
   to `terraform.tfvars` and run `terraform init && terraform apply`, or merge a change to `main` and
   let the pipeline apply it.
4. **Install the platform.** Store the Gemini key in Key Vault as `gemini-api-key`, then install the
   charts in `helm/` in order: `envoy-gateway`, `ollama`, `litellm`, `open-webui`. Each chart's
   `values.yaml` lists the values to set (tenant ID, Key Vault name, identity client ID, PostgreSQL
   host, and for the Gateway the allowed source IP ranges), mostly available from `terraform output`.
5. **Deploy the app.** Push to `main`: `app.yml` builds the image and deploys `helm/agent`.

Open WebUI is served on port 80 of the Gateway address and the todo app on port 8080.

To tear down, run `terraform destroy` in `terraform/environments/dev`. The bootstrap resources stay,
so the environment can be recreated at any time.

## Design decisions

- **Separate bootstrap.** The state backend can't store its own state, so it uses local state and
  lives outside the environment's lifecycle, protected by a delete lock and `prevent_destroy`.
- **Thin environment, reusable modules.** Each module owns one concern; `environments/dev` only
  composes them, so a new environment is a new folder with different variables.
- **Identity over keys.** Shared-key access on the state storage, the ACR admin user and AKS local
  accounts are all disabled; access is granted through Entra ID and Azure RBAC.
- **One model endpoint.** Routing, retries and the Gemini → Ollama fallback live in LiteLLM's config;
  clients only know LiteLLM, and LiteLLM and Ollama are not exposed outside the cluster.
- **Small, hardened app image.** Multi-stage build, static binary on distroless, non-root, read-only
  root filesystem, all capabilities dropped. Images are tagged with the commit SHA.
- **Built to be destroyed.** Fixed name suffixes keep resource names stable across recreation, and
  Key Vault is purged on destroy, so `destroy` and `apply` always work.
