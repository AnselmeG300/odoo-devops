# Sprint 4 - Infrastructure GCP avec Terraform et GKE

## Competences acquises

- Comprendre l'infrastructure as code : decrire le cloud dans des fichiers versionnes
- Ecrire et lire une configuration Terraform (provider, resource, variable, output)
- Provisionner un reseau GCP : VPC, sous-reseau, plages secondaires (VPC-native)
- Creer un cluster GKE et son node pool avec Terraform
- Gerer des comptes de service et des roles IAM en code
- Derouler le cycle Terraform a la main : init, plan, apply, destroy
- Recuperer les acces au cluster et y deployer l'application (suite des Sprints 2 et 3)
- Automatiser Terraform dans une pipeline, avec un etat partage dans GCS

---

## Methodologie du sprint : d'abord a la main, ensuite automatise

Comme au Sprint 3, deux phases dans cet ordre.

1. Phase 1 - Manuel : on installe Terraform sur la machine KillerCoda Ubuntu et on
   lance init, plan, apply a la main. On lit le plan, on comprend chaque ressource
   avant de l'appliquer.
2. Phase 2 - Automatise : on rejoue exactement ces etapes dans un workflow GitHub
   Actions, avec l'etat Terraform partage dans un bucket GCS.

Regle : on n'automatise Terraform qu'une fois le plan compris et applique a la main.

Ou tourne quoi : Terraform s'execute sur la machine KillerCoda Ubuntu (ou dans le
runner GitHub en Phase 2). Les ressources, elles, sont creees dans le projet GCP.
KillerCoda est le poste de pilotage, GCP est la cible.

---

## Arborescence du lab

```
04_terraform-gke/
  terraform/
    versions.tf                 versions de Terraform et du provider Google
    providers.tf                configuration du provider Google
    variables.tf                parametres d'entree (projet, region, tailles, manage_iam)
    network.tf                  VPC + sous-reseau + plages secondaires (pods, services)
    gke.tf                      cluster GKE VPC-native + node pool
    iam.tf                      comptes de service + roles IAM (conditionnes par manage_iam)
    artifact-registry.tf        depot d'images Docker
    outputs.tf                  sorties (dont la commande get-credentials)
    backend.tf                  etat local (Phase 1) ou GCS (Phase 2, a decommenter)
    terraform.tfvars.example    modele de valeurs a copier en terraform.tfvars
    .gitignore                  protege l'etat, la cle et les tfvars
  .github/workflows/terraform.yml   pipeline fmt/init/validate/plan/apply (Phase 2)
```

---

# =========================================================================
# PARTIE A - LES OBJETS ET LES INSTALLATIONS (a lire avant de commencer)
# =========================================================================

## A.1 - Les objets Terraform

- Provider : le plugin qui parle a une API (ici google). On lui donne le projet et
  la region. Declare dans versions.tf (version) et providers.tf (configuration).

- Resource : un objet d'infrastructure a creer et gerer (un reseau, un cluster, un
  compte de service). Forme : resource "type" "nom_local" { ... }. Le type vient du
  provider (google_compute_network), le nom_local sert a y faire reference ailleurs.

- Reference : une ressource peut pointer vers une autre. Exemple :
  network = google_compute_network.vpc.id. Terraform en deduit l'ordre de creation
  (le VPC avant le sous-reseau). On ne gere pas l'ordre a la main.

- Variable : un parametre d'entree, type et documente (variables.tf). Les valeurs
  reelles vont dans terraform.tfvars.

- tfvars : le fichier qui donne les valeurs des variables (terraform.tfvars). Non
  committe (secrets et choix propres a chaque personne).

- Output : une valeur exposee apres l'apply, lue avec terraform output. Ici on sort
  la commande get-credentials toute prete.

- Local (locals) : une valeur calculee une fois et reutilisee (ici l'email du compte
  de service des noeuds selon manage_iam).

- State (etat) : le fichier terraform.tfstate ou Terraform note ce qu'il a cree. Il
  compare l'etat au code pour decider quoi creer, modifier ou detruire. Local par
  defaut, partage dans GCS en Phase 2.

- Backend : l'endroit ou vit l'etat (local ou gcs). Declare dans backend.tf.

- Les commandes du cycle :
  - terraform init     : telecharge le provider et prepare le backend
  - terraform fmt      : reformate le code proprement
  - terraform validate : verifie la syntaxe et la coherence
  - terraform plan     : montre ce qui serait cree/modifie/detruit, SANS rien faire
  - terraform apply    : applique reellement (demande confirmation)
  - terraform destroy  : supprime tout ce que le code a cree
  - terraform output   : affiche les sorties

## A.2 - Les objets Google Cloud crees

- VPC (google_compute_network) : un reseau prive isole. On desactive la creation
  automatique de sous-reseaux pour creer le notre explicitement.

- Sous-reseau (google_compute_subnetwork) : une plage d'adresses dans une region.
  Il porte une plage principale (les noeuds) et deux plages secondaires.

- Plages secondaires (secondary_ip_range) : des plages d'adresses supplementaires du
  sous-reseau. En VPC-native, les Pods et les Services y prennent leurs IP.

- VPC-native (ip_allocation_policy) : le mode ou chaque Pod a une vraie IP du reseau,
  prise dans la plage secondaire "pods". C'est le mode recommande et attendu par GKE
  moderne.

- Cluster GKE (google_container_cluster) : le cluster Kubernetes manage. On lui
  rattache le VPC, le sous-reseau et les plages secondaires.

- Node pool (google_container_node_pool) : un groupe de noeuds de meme type, gere
  separement du cluster. On y fixe le type de machine, le nombre de noeuds, le compte
  de service et la maintenance (auto_repair, auto_upgrade).

- Compte de service (google_service_account) : un compte non humain. Ici deux : un
  pour les noeuds (droits minimaux), un pour la pipeline de deploiement (Sprint 3).

- Role IAM (google_project_iam_member) : attribue un role a un membre sur le projet.
  Noeuds : logging, monitoring, lecture des images. Deployeur : container.developer,
  artifactregistry.writer.

- Artifact Registry (google_artifact_registry_repository) : le depot d'images, cree
  a la main au Sprint 3, desormais gere par Terraform.

## A.3 - Les installations

Sur la machine KillerCoda Ubuntu (le poste de pilotage).

### Terraform

```bash
# Depot HashiCorp officiel
wget -O- https://apt.releases.hashicorp.com/gpg | sudo gpg --dearmor -o /usr/share/keyrings/hashicorp-archive-keyring.gpg
echo "deb [signed-by=/usr/share/keyrings/hashicorp-archive-keyring.gpg] https://apt.releases.hashicorp.com $(lsb_release -cs) main" | sudo tee /etc/apt/sources.list.d/hashicorp.list
sudo apt-get update && sudo apt-get install -y terraform

terraform version
```

Variante sans apt (binaire direct) :

```bash
TFVER=1.9.8
curl -sLo terraform.zip https://releases.hashicorp.com/terraform/${TFVER}/terraform_${TFVER}_linux_amd64.zip
unzip terraform.zip && sudo mv terraform /usr/local/bin/ && terraform version
```

### gcloud, kubectl, ytt, kapp

Deja installes aux Sprints 2 et 3. Rappel du strict necessaire ici :

```bash
# gcloud (si absent) : voir le README du Sprint 3, section A.3
gcloud version
# ytt et kapp (Carvel), pour deployer l'application a la fin
ytt version
kapp version
```

### La cle du compte de service (authentification)

Le provider Google et gcloud s'authentifient avec une CLE de compte de service au
format JSON (le fichier que tu as recupere depuis la console). On la pose dans un
fichier local key.json, JAMAIS committe (il est dans .gitignore).

```bash
# Enregistrer la cle (ne pas la coller dans un fichier du depot git)
nano key.json        # coller le contenu JSON, enregistrer

# Pour Terraform : variable d'environnement lue automatiquement par le provider
export GOOGLE_APPLICATION_CREDENTIALS="$PWD/key.json"

# Pour gcloud : activer le compte de service
gcloud auth activate-service-account --key-file=key.json
gcloud config set project PROJECT_ID    # ex. playground-s-11-xxxx
```

Securite : une cle privee ne se colle jamais dans un chat, un ticket ou un fichier
committe. Si une cle a ete exposee, il faut la revoquer et en generer une nouvelle.

---

# =========================================================================
# PARTIE B - PHASE 1 : TOUT A LA MAIN (terraform en terminal)
# =========================================================================

## Etape 1 - Preparer les variables

```bash
cd 04_terraform-gke/terraform
cp terraform.tfvars.example terraform.tfvars
nano terraform.tfvars        # renseigner project_id, region, etc.
```

Sur un projet playground a droits restreints (creation de comptes de service ou de
roles IAM refusee), ajouter dans terraform.tfvars :

```hcl
manage_iam = false
```

## Etape 2 - Authentification

```bash
export GOOGLE_APPLICATION_CREDENTIALS="$PWD/key.json"
gcloud config set project PROJECT_ID
# Activer les API si ce n'est pas deja fait (Sprint 3)
gcloud services enable container.googleapis.com compute.googleapis.com artifactregistry.googleapis.com
```

## Etape 3 - Initialiser

```bash
terraform init
```

Terraform telecharge le provider Google et prepare le backend local.

## Etape 4 - Lire le plan

```bash
terraform plan
```

Lire la sortie : chaque ligne "+ create" est une ressource qui sera creee (VPC,
sous-reseau, cluster, node pool, comptes de service, roles, depot d'images). Rien
n'est encore applique. C'est l'equivalent du diff kapp du Sprint 2.

## Etape 5 - Appliquer

```bash
terraform apply
```

Terraform remontre le plan et demande confirmation (yes). La creation du cluster
prend plusieurs minutes. A la fin, les outputs s'affichent.

## Etape 6 - Recuperer les acces au cluster

```bash
# La commande exacte est donnee par l'output
terraform output -raw get_credentials_command
# puis l'executer, par exemple :
gcloud container clusters get-credentials odoo-cluster --region europe-west1 --project PROJECT_ID

kubectl get nodes
```

## Etape 7 - Deployer l'application (suite des Sprints 2 et 3)

On reutilise la config Carvel du Sprint 2. Important : kapp SANS -n. Le namespace
odoo est deja defini dans les manifests ; passer -n ferait echouer le deploiement
(kapp placerait les ressources dans un namespace pas encore cree).

```bash
cd ../../02_02_helm-and-carvel

ytt -f config/ \
  --data-value odoo.image=europe-west1-docker.pkg.dev/PROJECT_ID/odoo/odoo-custom \
  --data-value odoo.tag=v1 \
  | kapp deploy -a odoo -f -

kubectl get pods -n odoo -w
```

## Etape 8 - Detruire (quand le lab est fini)

```bash
cd ../04_terraform-gke/terraform
terraform destroy
```

Terraform supprime tout ce qu'il a cree. Utile sur un playground pour ne rien laisser
tourner. Le cluster a deletion_protection = false pour permettre cette suppression.

---

# =========================================================================
# PARTIE C - PHASE 2 : AUTOMATISATION (GitHub Actions)
# =========================================================================

La pipeline rejoue la Phase 1 : fmt, init, validate, plan sur une Pull Request, puis
apply sur main. Le fichier est .github/workflows/terraform.yml.

## C.1 - L'etat partage dans GCS (prealable indispensable)

En pipeline, l'etat ne peut plus etre local : chaque execution repart sinon d'un etat
vide. On le met dans un bucket GCS, cree une seule fois a la main :

```bash
gsutil mb -l europe-west1 gs://PROJECT_ID-tfstate
gsutil versioning set on gs://PROJECT_ID-tfstate
```

Puis decommenter le bloc backend dans backend.tf avec le nom du bucket, et relancer :

```bash
terraform init -migrate-state
```

## C.2 - Le compte de service de la pipeline

Terraform cree beaucoup de choses : il lui faut un compte de service PUISSANT, distinct
du gh-deployer (qui ne fait que deployer des applications). Ce compte tf-admin se cree
une fois, a la main (Terraform ne peut pas creer le compte sous lequel il tourne) :

```bash
export SA=tf-admin
gcloud iam service-accounts create $SA --display-name="Terraform admin"
EMAIL="$SA@PROJECT_ID.iam.gserviceaccount.com"

for role in \
  roles/compute.networkAdmin \
  roles/container.admin \
  roles/iam.serviceAccountAdmin \
  roles/resourcemanager.projectIamAdmin \
  roles/artifactregistry.admin \
  roles/iam.serviceAccountUser \
  roles/storage.admin ; do
  gcloud projects add-iam-policy-binding PROJECT_ID --member="serviceAccount:$EMAIL" --role="$role"
done

gcloud iam service-accounts keys create tf-key.json --iam-account="$EMAIL"
# copier le contenu de tf-key.json dans le secret GitHub TF_SA_KEY, puis :
rm -f tf-key.json
```

Note : sur un projet playground, ces roles d'administration peuvent etre refuses. Dans
ce cas, la Phase 2 n'est pas possible sur ce projet : on reste en Phase 1 manuelle, ce
qui est deja l'essentiel du sprint.

## C.3 - Le secret a configurer

Dans le depot GitHub (Settings -> Secrets and variables -> Actions) :
- TF_SA_KEY : le contenu JSON de la cle du compte tf-admin.

## C.4 - Le declenchement

- Pull Request qui touche terraform/** : fmt, init, validate, plan. On relit le plan
  dans l'onglet Actions avant de fusionner.
- push sur main : apply automatique.

---

## Sprint 3 vs Sprint 4

| Sprint 3 (cluster a la main) | Sprint 4 (infra en code) |
|------------------------------|--------------------------|
| gcloud container clusters create | google_container_cluster dans Terraform |
| depot d'images cree en gcloud | google_artifact_registry_repository |
| comptes de service crees en gcloud | google_service_account + IAM en code |
| rien de versionne | toute l'infra dans des fichiers .tf |
| pas de plan avant creation | terraform plan montre tout avant apply |

## Ce que ca prepare

- Sprint 5 : administrer et diagnostiquer ce cluster avec K9S.
- Sprint 6 : le GitOps avec kapp-controller, sur l'infrastructure provisionnee ici.

---

## Depannage

### terraform init : erreur de provider ou de reseau
Verifier l'acces internet de la machine KillerCoda et reessayer. init telecharge le
provider Google depuis le registre Terraform.

### Error 403 : Permission denied (creation de SA ou IAM)
Le projet (souvent un playground) n'autorise pas la creation de comptes de service ou
l'attribution de roles. Mettre manage_iam = false dans terraform.tfvars et relancer
plan puis apply. Le node pool utilisera le compte de service par defaut du projet.

### Error 403 sur compute ou container
Les API ne sont pas activees. Lancer :
gcloud services enable container.googleapis.com compute.googleapis.com

### Le cluster se cree mais kubectl ne repond pas
Executer la commande get-credentials (output get_credentials_command), et verifier
que le plugin gke-gcloud-auth-plugin est installe (Sprint 3, section A.2).

### kapp : les ressources ne peuvent pas etre placees dans le namespace odoo
Ne pas passer -n a kapp. Le namespace odoo est cree par les manifests eux-memes ;
avec -n, kapp cible un namespace qui n'existe pas encore. Commande correcte :
ytt -f config/ | kapp deploy -a odoo -f -

### terraform destroy bloque sur le cluster
Verifier deletion_protection = false dans gke.tf (c'est le cas ici).

---

## Questions de validation

1. Quelle est la difference entre terraform plan et terraform apply ?
2. A quoi sert l'etat (terraform.tfstate) et pourquoi doit-il etre partage en pipeline ?
3. Pourquoi cree-t-on le node pool separement du cluster ?
4. Que sont les plages secondaires du sous-reseau, et a quoi servent-elles en VPC-native ?
5. Comment Terraform connait-il l'ordre de creation du VPC, du sous-reseau et du cluster ?
6. Que fait la variable manage_iam, et quand la mettre a false ?
7. Ou est stockee l'authentification Google, et pourquoi pas dans le code ?
8. Pourquoi deploie-t-on l'application avec kapp SANS l'option -n ?
9. Quels roles le compte de service tf-admin doit-il avoir, et pourquoi sont-ils larges ?
10. Qu'est-ce qui, cree a la main au Sprint 3, est desormais gere par Terraform ici ?
