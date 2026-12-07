# =============================================================================
# Provider Google
# =============================================================================
# Le provider est le plugin qui sait parler a l'API Google Cloud. Il a besoin
# du projet et de la region par defaut. L'authentification NE figure PAS ici :
# elle passe par la variable d'environnement GOOGLE_APPLICATION_CREDENTIALS qui
# pointe vers la cle du compte de service (voir le README). On ne met jamais de
# cle dans le code.
# =============================================================================
provider "google" {
  project = var.project_id
  region  = var.region
}
