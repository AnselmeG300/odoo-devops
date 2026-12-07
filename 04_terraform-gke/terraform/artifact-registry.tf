# =============================================================================
# Artifact Registry : le depot d'images (cree a la main au Sprint 3)
# =============================================================================
# Au Sprint 3, on creait ce depot avec une commande gcloud. Ici, c'est Terraform
# qui le gere : l'infrastructure devient du code versionne.
# =============================================================================
resource "google_artifact_registry_repository" "odoo" {
  location      = var.region
  repository_id = "odoo"
  format        = "DOCKER"
  description   = "Images Odoo EAZY Training"
}
