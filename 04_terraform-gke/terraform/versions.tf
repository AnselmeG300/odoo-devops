# =============================================================================
# Versions requises
# =============================================================================
# On epingle la version de Terraform et celle du provider Google. Epingler
# evite qu'une mise a jour inattendue du provider change le comportement du
# code d'un jour a l'autre.
# =============================================================================
terraform {
  required_version = ">= 1.5"

  required_providers {
    google = {
      source  = "hashicorp/google"
      version = "~> 6.0"
    }
  }
}
