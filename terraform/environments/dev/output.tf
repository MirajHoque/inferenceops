output "resource_group_name" {
  description = "Resource group of the dev environment"
  value       = azurerm_resource_group.this.name
}

output "aks_name" {
  description = "Name of the AKS cluster"
  value       = module.aks.name
}

output "aks_get_credentials" {
  description = "Command to fetch kubeconfig for the cluster"
  value       = "az aks get-credentials --resource-group ${azurerm_resource_group.this.name} --name ${module.aks.name} --overwrite-existing"
}

output "aks_oidc_issuer_url" {
  description = "OIDC issuer URL of the cluster"
  value       = module.aks.oidc_issuer_url
}

output "acr_login_server" {
  description = "Login server of the container registry"
  value       = module.acr.login_server
}

output "key_vault_name" {
  description = "Name of the Key Vault"
  value       = module.keyvault.name
}

output "key_vault_uri" {
  description = "URI of the Key Vault"
  value       = module.keyvault.vault_uri
}

output "postgres_fqdn" {
  description = "Private FQDN of the PostgreSQL server"
  value       = module.postgres.fqdn
}

output "postgres_database_name" {
  description = "Name of the application database"
  value       = module.postgres.database_name
}

output "postgres_admin_password_secret" {
  description = "Name of the Key Vault secret"
  value       = azurerm_key_vault_secret.postgres_admin_password.name
}

output "tenant_id" {
  description = "Entra ID tenant of the Key Vault and workload identities"
  value       = data.azurerm_client_config.current.tenant_id
}

output "postgres_administrator_login" {
  description = "Administrator login of the PostgreSQL server"
  value       = module.postgres.administrator_login
}

output "gateway_namespace" {
  description = "Kubernetes namespace of the gateway workloads"
  value       = local.gateway_namespace
}

output "workload_identity_client_ids" {
  description = "Client IDs of the workload identities, by workload"
  value       = { for k, v in azurerm_user_assigned_identity.workload : k => v.client_id }
}

output "open_webui_database_name" {
  description = "PostgreSQL database used by Open WebUI"
  value       = azurerm_postgresql_flexible_server_database.open_webui.name
}

output "agent_database_name" {
  description = "PostgreSQL database used by the todo agent"
  value       = azurerm_postgresql_flexible_server_database.agent.name
}
