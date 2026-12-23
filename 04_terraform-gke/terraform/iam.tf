# =============================================================================
# Comptes de service et roles IAM
# =============================================================================
# Deux comptes de service :
#   - gke-nodes : porte par les noeuds du cluster (droits minimaux)
#   - gh-deployer : utilise par la pipeline du Sprint 3 pour deployer
#
# Tout ce fichier est conditionne par var.manage_iam. Sur un projet playground
# a droits restreints (creation de SA ou IAM bloquee), mettre manage_iam=false :
# ces ressources ne seront pas creees, et le node pool utilisera le compte de
# service par defaut du projet (voir gke.tf).
# =============================================================================

# --- Compte de service des noeuds GKE ---
resource "google_service_account" "gke_nodes" {
  count        = var.manage_iam ? 1 : 0
  account_id   = "${var.cluster_name}-nodes"
  display_name = "Compte de service des noeuds GKE (${var.cluster_name})"

  depends_on = [google_project_service.apis]
}

# Roles minimaux pour les noeuds : journaux, metriques, lecture des images.
resource "google_project_iam_member" "gke_nodes_roles" {
  for_each = var.manage_iam ? toset([
    "roles/logging.logWriter",
    "roles/monitoring.metricWriter",
    "roles/monitoring.viewer",
    "roles/stackdriver.resourceMetadata.writer",
    "roles/artifactregistry.reader",
  ]) : toset([])

  project = var.project_id
  role    = each.value
  member  = "serviceAccount:${google_service_account.gke_nodes[0].email}"
}

# --- Compte de service de la pipeline de deploiement (Sprint 3) ---
resource "google_service_account" "deployer" {
  count        = var.manage_iam ? 1 : 0
  account_id   = "gh-deployer"
  display_name = "Deployeur GitHub Actions"

  depends_on = [google_project_service.apis]
}

# Droits de la pipeline : deployer sur GKE + pousser des images.
resource "google_project_iam_member" "deployer_roles" {
  for_each = var.manage_iam ? toset([
    "roles/container.developer",
    "roles/artifactregistry.writer",
  ]) : toset([])

  project = var.project_id
  role    = each.value
  member  = "serviceAccount:${google_service_account.deployer[0].email}"
}
