variable "name" {
  description = "Name of the PostgreSQL Flexible Server"
  type        = string

  validation {
    condition     = can(regex("^[a-z0-9][a-z0-9-]{1,61}[a-z0-9]$", var.name))
    error_message = "name must be 3-63 lowercase letters, digits or hyphens"
  }
}

variable "resource_group_name" {
  description = "Resource group to create the server in"
  type        = string
}

variable "location" {
  description = "Azure region for the server"
  type        = string
}

variable "postgres_version" {
  description = "PostgreSQL major version"
  type        = string
  default     = "16"
}

variable "sku_name" {
  description = "Compute SKU"
  type        = string
  default     = "B_Standard_B1ms"
}

variable "storage_mb" {
  description = "Storage size in MB"
  type        = number
  default     = 32768
}

variable "backup_retention_days" {
  description = "Days to keep automated backups"
  type        = number
  default     = 7

  validation {
    condition     = var.backup_retention_days >= 7 && var.backup_retention_days <= 35
    error_message = "backup_retention_days must be between 7 and 35"
  }
}

variable "administrator_login" {
  description = "Administrator user name"
  type        = string
  default     = "pgadmin"
}

variable "administrator_password" {
  description = "Administrator password"
  type        = string
  sensitive   = true
}

variable "delegated_subnet_id" {
  description = "ID of the subnet delegated to Microsoft.DBforPostgreSQL/flexibleServers"
  type        = string
}

variable "virtual_network_id" {
  description = "ID of the virtual network to link the private DNS zone to"
  type        = string
}

variable "database_name" {
  description = "Name of the application database to create"
  type        = string
  default     = "inferenceops"
}

variable "allowed_extensions" {
  description = "Extensions that may be created in the server"
  type        = list(string)
  default     = ["VECTOR"]
}

variable "tags" {
  description = "Tags applied to every taggable resource"
  type        = map(string)
  default     = {}
}
