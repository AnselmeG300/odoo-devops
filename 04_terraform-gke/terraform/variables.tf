# =============================================================================
# Variables d'entree
# =============================================================================
# Une variable est un parametre du code. On lui donne un type, une description
# et souvent une valeur par defaut. Les valeurs reelles sont fournies dans
# terraform.tfvars (voir terraform.tfvars.example).
# =============================================================================

variable "project_id" {
  type        = string
  description = "Identifiant du projet GCP (ex. playground-s-11-xxxx)"
}

# Le playground n'autorise que certaines regions US (us-east4 par exemple).
variable "region" {
  type        = string
  description = "Region GCP ou creer le reseau, le cluster et le depot d'images"
  default     = "us-east4"
}

# Zone unique ou placer les noeuds. Le cluster reste regional (plan de controle
# replique), mais ses noeuds ne sont crees que dans cette zone : 1 noeud au lieu
# de 1 par zone (3), pour rester dans les quotas du playground.
# Doit appartenir a la region (ex. us-east4-a pour us-east4).
variable "zone" {
  type        = string
  description = "Zone des noeuds du cluster (doit appartenir a la region)"
  default     = "us-east4-a"
}

variable "cluster_name" {
  type        = string
  description = "Nom du cluster GKE (sert aussi de prefixe au VPC et au sous-reseau)"
  default     = "odoo-cluster"
}

variable "environment" {
  type        = string
  description = "Environnement logique (lab, dev, prod) : pose en label sur les noeuds"
  default     = "lab"
}

variable "node_machine_type" {
  type        = string
  description = "Type de machine des noeuds du node pool"
  default     = "e2-standard-2"
}

variable "node_count" {
  type        = number
  description = "Nombre de noeuds dans le node pool"
  default     = 1
}

# Interrupteur pour les projets playground a droits restreints.
# false (defaut) : Terraform NE cree NI comptes de service NI IAM (les noeuds
#         utilisent le compte de service par defaut du projet). C'est le cas du
#         playground : le compte principal ne peut pas creer de SA.
# true  : Terraform cree les comptes de service et les roles IAM (projet ou
#         l'on a les droits d'administration IAM).
variable "manage_iam" {
  type        = bool
  description = "Gerer les comptes de service et les roles IAM via Terraform"
  default     = false
}

# Plages d'adresses du sous-reseau et des plages secondaires (VPC-native).
variable "subnet_cidr" {
  type        = string
  description = "Plage principale du sous-reseau (noeuds)"
  default     = "10.10.0.0/16"
}

variable "pods_cidr" {
  type        = string
  description = "Plage secondaire pour les Pods"
  default     = "10.20.0.0/16"
}

variable "services_cidr" {
  type        = string
  description = "Plage secondaire pour les Services"
  default     = "10.30.0.0/20"
}
