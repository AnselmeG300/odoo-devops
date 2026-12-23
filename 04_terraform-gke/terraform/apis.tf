# =============================================================================
# Activation des API Google Cloud
# =============================================================================
# Un projet neuf (ex. un nouveau playground) n'a pas les API Compute, GKE et
# Artifact Registry activees : sans elles, chaque creation echoue en 403.
# Au Sprint 3 on les activait avec "gcloud services enable". Ici, Terraform les
# active lui-meme, ce qui rend la pipeline autonome sur un projet neuf.
#
# L'API IAM n'est activee que si Terraform gere les comptes de service.
# disable_on_destroy = false : terraform destroy ne desactive pas les API (les
# desactiver casserait d'autres usages du projet et prend du temps).
# =============================================================================
locals {
  required_apis = concat(
    [
      # Desactivee sur un playground neuf ; utilisee par gcloud et Terraform
      # pour lire le projet.
      "cloudresourcemanager.googleapis.com",
      "compute.googleapis.com",
      "container.googleapis.com",
      "artifactregistry.googleapis.com",
    ],
    var.manage_iam ? ["iam.googleapis.com"] : []
  )
}

resource "google_project_service" "apis" {
  for_each = toset(local.required_apis)

  project            = var.project_id
  service            = each.value
  disable_on_destroy = false
}
