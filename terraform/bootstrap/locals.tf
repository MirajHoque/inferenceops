locals {
  # Naming: <type>-<project>-<purpose>
  resource_group_name = "rg-${var.project}-tfstate"
  container_name      = "tfstate"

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
