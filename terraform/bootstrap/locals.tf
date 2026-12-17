locals {
  # Naming: <type>-<project>-<purpose>
  resource_group_name = "rg-${var.project}-tfstate"
  container_name      = "tfstate"

  github_app_name = "app-${var.project}-github-actions"

  # OIDC token
  github_owner        = split("/", var.github_repository)[0]
  github_repo         = split("/", var.github_repository)[1]
  github_subject_repo = "repo:${local.github_owner}@${var.github_owner_id}/${local.github_repo}@${var.github_repository_id}"

  github_oidc_subjects = {
    pull-request = "${local.github_subject_repo}:pull_request"
    main-branch  = "${local.github_subject_repo}:ref:refs/heads/main"
    environment  = "${local.github_subject_repo}:environment:${var.github_environment}"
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
