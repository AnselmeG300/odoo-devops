# =============================================================================
# Reseau : VPC + sous-reseau avec plages secondaires (VPC-native)
# =============================================================================
# GKE en mode VPC-native donne a chaque Pod une vraie adresse IP du reseau,
# prise dans une PLAGE SECONDAIRE du sous-reseau. Il faut donc trois plages :
#   - principale : les noeuds du cluster
#   - secondaire "pods"     : les Pods
#   - secondaire "services" : les Services (ClusterIP)
# =============================================================================

# Le VPC : un reseau prive isole. auto_create_subnetworks = false car on cree
# notre sous-reseau a la main (sinon GCP en cree un par region, non souhaite).
resource "google_compute_network" "vpc" {
  name                    = "${var.cluster_name}-vpc"
  auto_create_subnetworks = false

  # L'API Compute doit etre activee avant (voir apis.tf).
  depends_on = [google_project_service.apis]
}

# Le sous-reseau, dans la region choisie, avec ses deux plages secondaires.
resource "google_compute_subnetwork" "subnet" {
  name          = "${var.cluster_name}-subnet"
  region        = var.region
  network       = google_compute_network.vpc.id
  ip_cidr_range = var.subnet_cidr

  secondary_ip_range {
    range_name    = "pods"
    ip_cidr_range = var.pods_cidr
  }

  secondary_ip_range {
    range_name    = "services"
    ip_cidr_range = var.services_cidr
  }

  # Permet aux noeuds sans IP publique d'atteindre les API Google.
  private_ip_google_access = true
}
