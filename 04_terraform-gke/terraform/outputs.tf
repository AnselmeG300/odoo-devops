# =============================================================================
# Sorties (outputs)
# =============================================================================
# Un output expose une valeur apres l'apply : on la lit avec terraform output.
# Ici, on donne tout de suite la commande get-credentials a copier-coller.
# =============================================================================

output "cluster_name" {
  description = "Nom du cluster GKE cree"
  value       = google_container_cluster.primary.name
}

output "region" {
  description = "Region du cluster"
  value       = var.region
}

output "get_credentials_command" {
  description = "Commande pour recuperer les acces kubectl au cluster"
  value       = "gcloud container clusters get-credentials ${google_container_cluster.primary.name} --region ${var.region} --project ${var.project_id}"
}

output "artifact_registry" {
  description = "Adresse de base du depot d'images"
  value       = "${var.region}-docker.pkg.dev/${var.project_id}/${google_artifact_registry_repository.odoo.repository_id}"
}

output "deployer_sa_email" {
  description = "Email du compte de service de deploiement (vide si manage_iam=false)"
  value       = var.manage_iam ? google_service_account.deployer[0].email : "non gere (manage_iam=false)"
}
