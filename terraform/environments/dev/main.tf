data "azurerm_client_config" "current" {}

resource "azurerm_resource_group" "this" {
  name     = local.resource_group_name
  location = var.location
  tags     = local.tags
}

# -----------------------------------------------------------------------------
# Modules
# -----------------------------------------------------------------------------

module "network" {
  source = "../../modules/network"

  resource_group_name    = azurerm_resource_group.this.name
  location               = azurerm_resource_group.this.location
  vnet_name              = local.vnet_name
  address_space          = var.vnet_address_space
  aks_subnet_name        = "snet-aks"
  aks_subnet_prefix      = var.aks_subnet_prefix
  postgres_subnet_name   = "snet-postgres"
  postgres_subnet_prefix = var.postgres_subnet_prefix
  tags                   = local.tags
}

module "aks" {
  source = "../../modules/aks"

  name                     = local.aks_name
  resource_group_name      = azurerm_resource_group.this.name
  location                 = azurerm_resource_group.this.location
  dns_prefix               = local.name
  node_resource_group_name = local.node_resource_group_name
  kubernetes_version       = var.kubernetes_version
  node_vm_size             = var.aks_node_vm_size
  node_count               = var.aks_node_count
  vnet_subnet_id           = module.network.aks_subnet_id
  tenant_id                = data.azurerm_client_config.current.tenant_id
  tags                     = local.tags
}

module "acr" {
  source = "../../modules/acr"

  name                = local.acr_name
  resource_group_name = azurerm_resource_group.this.name
  location            = azurerm_resource_group.this.location
  tags                = local.tags
}

module "keyvault" {
  source = "../../modules/keyvault"

  name                = local.key_vault_name
  resource_group_name = azurerm_resource_group.this.name
  location            = azurerm_resource_group.this.location
  tenant_id           = data.azurerm_client_config.current.tenant_id
  tags                = local.tags
}

module "postgres" {
  source = "../../modules/postgres"

  name                   = local.postgres_name
  resource_group_name    = azurerm_resource_group.this.name
  location               = azurerm_resource_group.this.location
  postgres_version       = var.postgres_version
  sku_name               = var.postgres_sku_name
  administrator_password = random_password.postgres_admin.result
  delegated_subnet_id    = module.network.postgres_subnet_id
  virtual_network_id     = module.network.vnet_id
  tags                   = local.tags
}

# -----------------------------------------------------------------------------
# Role assignments
# -----------------------------------------------------------------------------

resource "azurerm_role_assignment" "aks_network_contributor" {
  scope                = module.network.aks_subnet_id
  role_definition_name = "Network Contributor"
  principal_id         = module.aks.principal_id
}

# Nodes pull images from ACR with the kubelet identity
resource "azurerm_role_assignment" "aks_acr_pull" {
  scope                            = module.acr.id
  role_definition_name             = "AcrPull"
  principal_id                     = module.aks.kubelet_identity_object_id
  skip_service_principal_aad_check = true
}

resource "azurerm_role_assignment" "aks_cluster_admin" {
  for_each = toset(var.admin_object_ids)

  scope                = module.aks.id
  role_definition_name = "Azure Kubernetes Service RBAC Cluster Admin"
  principal_id         = each.value
}

resource "azurerm_role_assignment" "kv_secrets_officer" {
  for_each = toset(var.admin_object_ids)

  scope                = module.keyvault.id
  role_definition_name = "Key Vault Secrets Officer"
  principal_id         = each.value
}

# -----------------------------------------------------------------------------
# PostgreSQL admin password, generated and stored in Key Vault
# -----------------------------------------------------------------------------

resource "random_password" "postgres_admin" {
  length           = 32
  special          = true
  override_special = "-_.~"
  min_lower        = 1
  min_upper        = 1
  min_numeric      = 1
  min_special      = 1
}

resource "time_sleep" "kv_rbac_propagation" {
  create_duration = "60s"
  depends_on      = [azurerm_role_assignment.kv_secrets_officer]
}

resource "azurerm_key_vault_secret" "postgres_admin_password" {
  name         = "postgres-admin-password"
  value        = random_password.postgres_admin.result
  key_vault_id = module.keyvault.id
  content_type = "password"
  tags         = local.tags

  depends_on = [time_sleep.kv_rbac_propagation]
}

# -----------------------------------------------------------------------------
# Gateway: workload identities, generated secrets and the Open WebUI database
# -----------------------------------------------------------------------------

# One identity per workload
resource "azurerm_user_assigned_identity" "workload" {
  for_each = local.workload_service_accounts

  name                = "id-${local.name}-${each.key}"
  resource_group_name = azurerm_resource_group.this.name
  location            = azurerm_resource_group.this.location
  tags                = local.tags
}

resource "azurerm_federated_identity_credential" "workload" {
  for_each = local.workload_service_accounts

  name                      = "aks-${each.key}"
  user_assigned_identity_id = azurerm_user_assigned_identity.workload[each.key].id
  audience                  = ["api://AzureADTokenExchange"]
  issuer                    = module.aks.oidc_issuer_url
  subject                   = "system:serviceaccount:${local.gateway_namespace}:${each.value}"
}

resource "azurerm_role_assignment" "workload_kv_secrets_user" {
  for_each = local.workload_service_accounts

  scope                = module.keyvault.id
  role_definition_name = "Key Vault Secrets User"
  principal_id         = azurerm_user_assigned_identity.workload[each.key].principal_id
}

resource "random_password" "litellm_master_key" {
  length  = 40
  special = false
}

resource "azurerm_key_vault_secret" "litellm_master_key" {
  name         = "litellm-master-key"
  value        = "sk-${random_password.litellm_master_key.result}"
  key_vault_id = module.keyvault.id
  content_type = "api-key"
  tags         = local.tags

  depends_on = [time_sleep.kv_rbac_propagation]
}

resource "random_password" "open_webui_secret_key" {
  length  = 48
  special = false
}

resource "azurerm_key_vault_secret" "open_webui_secret_key" {
  name         = "open-webui-secret-key"
  value        = random_password.open_webui_secret_key.result
  key_vault_id = module.keyvault.id
  content_type = "session-signing-key"
  tags         = local.tags

  depends_on = [time_sleep.kv_rbac_propagation]
}

resource "azurerm_postgresql_flexible_server_database" "open_webui" {
  name      = "openwebui"
  server_id = module.postgres.id
  charset   = "UTF8"
  collation = "en_US.utf8"
}

# -----------------------------------------------------------------------------
# Agent: JWT signing secret and database
# -----------------------------------------------------------------------------

resource "random_password" "agent_jwt_secret" {
  length  = 48
  special = false
}

resource "azurerm_key_vault_secret" "agent_jwt_secret" {
  name         = "agent-jwt-secret"
  value        = random_password.agent_jwt_secret.result
  key_vault_id = module.keyvault.id
  content_type = "jwt-signing-key"
  tags         = local.tags

  depends_on = [time_sleep.kv_rbac_propagation]
}

resource "azurerm_postgresql_flexible_server_database" "agent" {
  name      = "todo"
  server_id = module.postgres.id
  charset   = "UTF8"
  collation = "en_US.utf8"
}
