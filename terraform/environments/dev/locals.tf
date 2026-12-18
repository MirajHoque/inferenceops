locals {
  # Naming: <type>-<project>-<environment>[-<suffix>]
  name = "${var.project}-${var.environment}"

  resource_group_name      = "rg-${local.name}"
  node_resource_group_name = "rg-${local.name}-aks-nodes"
  vnet_name                = "vnet-${local.name}"
  aks_name                 = "aks-${local.name}"
  # Globally unique names get the fixed suffix
  acr_name       = "acr${var.project}${var.environment}${var.name_suffix}"
  key_vault_name = "kv-${local.name}-${var.name_suffix}"
  postgres_name  = "psql-${local.name}-${var.name_suffix}"

  # Kubernetes namespace and service accounts of the gateway workloads
  gateway_namespace = "llm"
  workload_service_accounts = {
    litellm    = "litellm"
    open-webui = "open-webui"
    agent      = "agent"
  }

  tags = merge(
    {
      project     = var.project
      environment = var.environment
      managed_by  = "terraform"
    },
    var.tags,
  )
}
