variable "resource_group_name" {
  description = "Resource group to create the network in"
  type        = string
}

variable "location" {
  description = "Azure region for the network"
  type        = string
}

variable "vnet_name" {
  description = "Name of the virtual network"
  type        = string
}

variable "address_space" {
  description = "Address space of the virtual network"
  type        = list(string)

  validation {
    condition     = alltrue([for cidr in var.address_space : can(cidrhost(cidr, 0))])
    error_message = "address_space must contain valid CIDR blocks"
  }
}

variable "aks_subnet_name" {
  description = "Name of the subnet for AKS nodes"
  type        = string
}

variable "aks_subnet_prefix" {
  description = "CIDR of the AKS node subnet"
  type        = string

  validation {
    condition     = can(cidrhost(var.aks_subnet_prefix, 0))
    error_message = "aks_subnet_prefix must be a valid CIDR block"
  }
}

variable "postgres_subnet_name" {
  description = "Name of the subnet delegated to PostgreSQL Flexible Server"
  type        = string
}

variable "postgres_subnet_prefix" {
  description = "CIDR of the PostgreSQL subnet"
  type        = string

  validation {
    condition     = can(cidrhost(var.postgres_subnet_prefix, 0)) && tonumber(split("/", var.postgres_subnet_prefix)[1]) <= 28
    error_message = "postgres_subnet_prefix must be a valid CIDR block of /28 or larger"
  }
}

variable "tags" {
  description = "Tags applied to every taggable resource"
  type        = map(string)
  default     = {}
}
