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
#
# Le nom du bucket n'est PAS ecrit ici : il change a chaque nouveau playground.
# On le donne a l'init (configuration partielle du backend) :
#   terraform init -backend-config="bucket=PROJECT_ID-tfstate"
# En pipeline, il vient de la variable GitHub TF_STATE_BUCKET.
# =============================================================================

# terraform {
#   backend "gcs" {
#     prefix = "gke/odoo"             # dossier logique dans le bucket
#   }
# }
