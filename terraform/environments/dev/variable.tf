variable "subscription_id" {
  description = "Azure subscription ID to deploy"
  type        = string

  validation {
    condition     = can(regex("^[0-9a-fA-F]{8}-([0-9a-fA-F]{4}-){3}[0-9a-fA-F]{12}$", var.subscription_id))
    error_message = "subscription_id must be a GUID"
  }
}

variable "location" {
  description = "Azure region for all resources"
  type        = string
  default     = "koreacentral"
}

variable "project" {
  description = "Project name used in resource names and tags"
  type        = string
  default     = "inferenceops"

  validation {
    condition     = can(regex("^[a-z0-9]{3,16}$", var.project))
    error_message = "project must be 3-16 lowercase letters or digits"
  }
}

variable "environment" {
  description = "Environment name used in resource names and tags"
  type        = string
  default     = "dev"

  validation {
    condition     = can(regex("^[a-z0-9]{2,8}$", var.environment))
    error_message = "environment must be 2-8 lowercase letters or digits"
  }
}

variable "name_suffix" {
  description = "Short fixed suffix that makes globally unique names"
  type        = string

  validation {
    condition     = can(regex("^[a-z0-9]{2,4}$", var.name_suffix))
    error_message = "name_suffix must be 2-4 lowercase letters or digits"
  }
}

# ----- Network -----

variable "vnet_address_space" {
  description = "Address space of the virtual network"
  type        = list(string)
  default     = ["10.10.0.0/16"]
}

variable "aks_subnet_prefix" {
  description = "CIDR of the AKS node subnet"
  type        = string
  default     = "10.10.0.0/24"
}

variable "postgres_subnet_prefix" {
  description = "CIDR of the subnet delegated to PostgreSQL"
  type        = string
  default     = "10.10.1.0/28"
}

# ----- AKS -----

variable "kubernetes_version" {
  description = "Kubernetes version for AKS. null (default version)"
  type        = string
  default     = null
}

variable "aks_node_vm_size" {
  description = "VM size of the AKS node"
  type        = string
  default     = "Standard_B2s_v2"
}

variable "aks_node_count" {
  description = "Number of AKS nodes"
  type        = number
  default     = 1
}

# ----- PostgreSQL -----

variable "postgres_version" {
  description = "PostgreSQL major version"
  type        = string
  default     = "16"
}

variable "postgres_sku_name" {
  description = "PostgreSQL compute SKU"
  type        = string
  default     = "B_Standard_B2ats_v2"
}

variable "admin_object_ids" {
  description = "Object IDs of the users and service principals"
  type        = list(string)

  validation {
    condition     = length(var.admin_object_ids) > 0 && alltrue([for id in var.admin_object_ids : can(regex("^[0-9a-fA-F]{8}-([0-9a-fA-F]{4}-){3}[0-9a-fA-F]{12}$", id))])
    error_message = "admin_object_ids must contain at least one object ID (GUID)"
  }
}

variable "tags" {
  description = "Extra tags merged into the default tags on every resource"
  type        = map(string)
  default     = {}
}
