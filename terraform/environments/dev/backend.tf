terraform {
  backend "azurerm" {
    resource_group_name  = "rg-inferenceops-tfstate"
    storage_account_name = "stinferenceopstfstate"
    container_name       = "tfstate"
    key                  = "dev/terraform.tfstate"
    use_azuread_auth     = true
  }
}
