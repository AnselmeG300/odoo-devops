# =============================================================================
# Backend d'etat (state)
# =============================================================================
# L'ETAT (terraform.tfstate) est le fichier ou Terraform note ce qu'il a cree,
# pour savoir quoi modifier ou supprimer ensuite. Par defaut il est LOCAL (un
# fichier sur la machine) : parfait pour la Phase 1 manuelle.
#
# En Phase 2 (pipeline), l'etat doit etre PARTAGE et verrouille, sinon deux
# executions se marchent dessus. On le met alors dans un bucket GCS. Decommenter
# le bloc ci-dessous apres avoir cree le bucket (voir le README, Partie C).
# =============================================================================

# terraform {
#   backend "gcs" {
#     bucket = "mon-projet-tfstate"   # bucket GCS a creer au prealable
#     prefix = "gke/odoo"             # dossier logique dans le bucket
#   }
# }
