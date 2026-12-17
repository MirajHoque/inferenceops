locals {
  # Naming: <type>-<project>-<purpose>
  resource_group_name = "rg-${var.project}-tfstate"
  container_name      = "tfstate"

  github_app_name = "app-${var.project}-github-actions"

  # OIDC token
  github_oidc_subjects = {
    pull-request = "repo:${var.github_repository}:pull_request"
    main-branch  = "repo:${var.github_repository}:ref:refs/heads/main"
    environment  = "repo:${var.github_repository}:environment:${var.github_environment}"
  }

  github_assignable_roles = [
    "AcrPull",
    "Network Contributor",
    "Azure Kubernetes Service RBAC Cluster Admin",
    "Key Vault Secrets Officer",
    "Key Vault Secrets User",
  ]

  tags = merge(
    {
      project     = var.project
      environment = "shared"
      component   = "tfstate"
      managed_by  = "terraform"
    },
    var.tags,
  )
}
