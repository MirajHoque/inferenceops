output "id" {
  description = "ID of the container registry"
  value       = azurerm_container_registry.this.id
}

output "name" {
  description = "Name of the container registry"
  value       = azurerm_container_registry.this.name
}

output "login_server" {
  description = "Login server of the registry, used in image references"
  value       = azurerm_container_registry.this.login_server
}
