output "resource_group_name" {
  description = "Resource group that holds the state storage account."
  value       = azurerm_resource_group.tfstate.name
}

output "storage_account_name" {
  description = "Storage account that holds Terraform state."
  value       = azurerm_storage_account.tfstate.name
}

output "container_name" {
  description = "Blob container that holds Terraform state."
  value       = azurerm_storage_container.tfstate.name
}
