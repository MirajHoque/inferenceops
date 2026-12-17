variable "subscription_id" {
  description = "Azure subscription ID to deploy the state backend"
  type        = string

  validation {
    condition     = can(regex("^[0-9a-fA-F]{8}-([0-9a-fA-F]{4}-){3}[0-9a-fA-F]{12}$", var.subscription_id))
    error_message = "subscription_id must be a GUID"
  }
}

variable "location" {
  description = "Azure region for the state backend"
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

variable "storage_account_name" {
  description = "Name of the state storage account"
  type        = string

  validation {
    condition     = can(regex("^[a-z0-9]{3,24}$", var.storage_account_name))
    error_message = "storage_account_name must be 3-24 lowercase letters or digits (no hyphens)"
  }
}

variable "soft_delete_retention_days" {
  description = "Days that deleted state blobs and containers can be recovered"
  type        = number
  default     = 14

  validation {
    condition     = var.soft_delete_retention_days >= 1 && var.soft_delete_retention_days <= 365
    error_message = "soft_delete_retention_days must be between 1 and 365"
  }
}

variable "state_version_retention_days" {
  description = "Days to keep previous versions of state blobs before the lifecycle policy deletes them"
  type        = number
  default     = 90

  validation {
    condition     = var.state_version_retention_days >= 1
    error_message = "state_version_retention_days must be at least 1"
  }
}

variable "enable_delete_lock" {
  description = "Put a CanNotDelete lock on the state resource group so it cannot be removed by accident"
  type        = bool
  default     = true
}

variable "github_repository" {
  description = "GitHub repository"
  type        = string

  validation {
    condition     = can(regex("^[A-Za-z0-9_.-]+/[A-Za-z0-9_.-]+$", var.github_repository))
    error_message = "github_repository must be in the form owner/name"
  }
}

variable "github_owner_id" {
  description = "Numeric ID of the GitHub repository owner"
  type        = number
}

variable "github_repository_id" {
  description = "Numeric ID of the GitHub repository"
  type        = number
}

variable "github_environment" {
  description = "GitHub environment"
  type        = string
  default     = "dev"
}

variable "tags" {
  description = "Extra tags merged into the default tags on every resource"
  type        = map(string)
  default     = {}
}
