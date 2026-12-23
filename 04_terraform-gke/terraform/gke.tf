# =============================================================================
# Cluster GKE (VPC-native) + node pool gere separement
# =============================================================================
# Bonne pratique : on retire le node pool par defaut du cluster et on en cree
# un explicitement. On garde ainsi la main sur le type de machine, le nombre de
# noeuds, le compte de service et la maintenance, sans recreer le cluster.
# =============================================================================

# Si manage_iam est actif, les noeuds utilisent le compte de service dedie ;
# sinon, le compte de service par defaut du projet (email laisse a null).
locals {
  node_service_account = var.manage_iam ? google_service_account.gke_nodes[0].email : null
}

resource "google_container_cluster" "primary" {
  name     = var.cluster_name
  location = var.region

  network    = google_compute_network.vpc.id
  subnetwork = google_compute_subnetwork.subnet.id

  # Cluster regional, mais noeuds dans une seule zone : 1 noeud par node pool au
  # lieu de 1 par zone de la region (quotas du playground).
  node_locations = [var.zone]

  # VPC-native : les Pods et Services prennent leurs IP dans les plages
  # secondaires definies dans network.tf.
  ip_allocation_policy {
    cluster_secondary_range_name  = "pods"
    services_secondary_range_name = "services"
  }

  # On supprime le node pool par defaut pour gerer le notre (ci-dessous).
  remove_default_node_pool = true
  initial_node_count       = 1

  release_channel {
    channel = "REGULAR"
  }

  # En lab, on autorise la suppression du cluster par terraform destroy.
  # En production, passer a true pour eviter une suppression accidentelle.
  deletion_protection = false

  # L'API GKE doit etre activee avant (voir apis.tf).
  depends_on = [google_project_service.apis]

  lifecycle {
    # Erreur claire au plan si la zone n'est pas dans la region choisie.
    precondition {
      condition     = startswith(var.zone, "${var.region}-")
      error_message = "La variable zone doit appartenir a la region (ex. region = us-east4 => zone = us-east4-a)."
    }
  }
}

resource "google_container_node_pool" "primary_nodes" {
  name     = "${var.cluster_name}-pool"
  location = var.region
  cluster  = google_container_cluster.primary.name

  # node_count est un nombre de noeuds PAR ZONE : avec une seule zone, on a
  # exactement node_count noeuds.
  node_locations = [var.zone]
  node_count     = var.node_count

  node_config {
    machine_type = var.node_machine_type
    disk_size_gb = 50
    disk_type    = "pd-standard"

    # null => compte de service par defaut du projet (cas manage_iam=false)
    service_account = local.node_service_account

    oauth_scopes = [
      "https://www.googleapis.com/auth/cloud-platform",
    ]

    labels = {
      environment = var.environment
    }
  }

  management {
    auto_repair  = true
    auto_upgrade = true
  }
}
