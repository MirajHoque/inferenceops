variable "name" {
  description = "Name of the AKS cluster"
  type        = string
}

variable "resource_group_name" {
  description = "Resource group to create the cluster in"
  type        = string
}

variable "location" {
  description = "Azure region for the cluster"
  type        = string
}

variable "dns_prefix" {
  description = "DNS prefix for the cluster API server"
  type        = string
}

variable "node_resource_group_name" {
  description = "Name of the resource group AKS creates for node resources"
  type        = string
}

variable "kubernetes_version" {
  description = "Kubernetes version. null (AKS default)"
  type        = string
  default     = null
}

variable "sku_tier" {
  description = "AKS pricing tier"
  type        = string
  default     = "Free"

  validation {
    condition     = contains(["Free", "Standard", "Premium"], var.sku_tier)
    error_message = "sku_tier must be Free, Standard or Premium"
  }
}

variable "node_vm_size" {
  description = "VM size of the system node pool"
  type        = string
}

variable "node_count" {
  description = "Number of nodes in the system node pool"
  type        = number
  default     = 1

  validation {
    condition     = var.node_count >= 1 && var.node_count <= 3
    error_message = "node_count must be between 1 and 3"
  }
}

variable "os_disk_size_gb" {
  description = "OS disk size of each node in GB"
  type        = number
  default     = 64
}

variable "vnet_subnet_id" {
  description = "ID of the subnet the nodes are placed in"
  type        = string
}

variable "pod_cidr" {
  description = "CIDR for pod IPs (Azure CNI Overlay)"
  type        = string
  default     = "192.168.0.0/16"
}

variable "service_cidr" {
  description = "CIDR for Kubernetes service IPs"
  type        = string
  default     = "172.16.0.0/16"
}

variable "dns_service_ip" {
  description = "IP of the cluster DNS service"
  type        = string
  default     = "172.16.0.10"
}

variable "tenant_id" {
  description = "Entra ID tenant used for cluster authentication and Azure RBAC"
  type        = string
}

variable "tags" {
  description = "Tags applied to every taggable resource"
  type        = map(string)
  default     = {}
}
