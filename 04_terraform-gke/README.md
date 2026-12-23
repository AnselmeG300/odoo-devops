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
    variables.tf                parametres d'entree (projet, region, zone, tailles, manage_iam)
    apis.tf                     activation des API Compute, GKE, Artifact Registry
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

Important : comme au Sprint 3, ce dossier devient un depot GitHub SEPARE en Phase 2.
Le CONTENU de 04_terraform-gke/ devient la racine du depot (le dossier .github/ doit
etre a la racine, sinon GitHub ignore le workflow).

Nom du depot utilise dans les exemples : odoo-infra (a cote de odoo-app et
odoo-deploy du Sprint 3).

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

- API (google_project_service) : un projet neuf n'a pas les API Compute, GKE et
  Artifact Registry activees. Terraform les active avant de creer le reste
  (depends_on), ce qui remplace le "gcloud services enable" du Sprint 3.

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
  rattache le VPC, le sous-reseau et les plages secondaires. Il est regional (plan de
  controle replique dans la region), mais ses noeuds sont places dans une seule zone
  (node_locations = [var.zone]) : sinon GKE cree node_count noeuds PAR zone, soit
  3 fois plus, ce qui depasse vite les quotas du playground.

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

### L'authentification : le compte principal

Sur le playground, le compte de service fourni (cli-service-account-1) n'a pas assez de
droits pour creer le reseau, le cluster ou le depot d'images. Le compte principal
(cloud_user_p_xxx@linuxacademygclabs.com) ne peut pas non plus lui en donner, ni creer
un autre compte de service. On utilise donc directement le COMPTE PRINCIPAL, avec les
identifiants par defaut de l'application (ADC, Application Default Credentials) :

```bash
# Surtout pas de cle de compte de service en parallele : elle serait prioritaire
unset GOOGLE_APPLICATION_CREDENTIALS

# Pour gcloud : se connecter avec le compte principal
# (inutile dans Cloud Shell : on y est deja connecte en cloud_user_p_xxx)
gcloud auth login --no-launch-browser
gcloud config set project PROJECT_ID    # ex. playground-s-11-xxxx

# Pour Terraform : generer les ADC du compte principal
# (dans Cloud Shell, repondre Y a l'avertissement "running on a Google Compute
#  Engine virtual machine", et y a la proposition d'activer cloudresourcemanager)
gcloud auth application-default login --no-launch-browser
gcloud auth application-default set-quota-project PROJECT_ID
```

La seconde commande cree le fichier application_default_credentials.json (type
"authorized_user") dans le dossier de configuration de gcloud. Le provider Google le
lit automatiquement quand GOOGLE_APPLICATION_CREDENTIALS n'est pas definie. C'est
aussi ce fichier qu'on donnera a la pipeline en Phase 2.

Ou est ce fichier ? Cela depend de la machine :
- KillerCoda / Linux : ~/.config/gcloud/application_default_credentials.json
- Cloud Shell : dans un dossier temporaire du type /tmp/tmp.XXXX/ (variable
  CLOUDSDK_CONFIG), affiche par la commande ("Credentials saved to file: ...").

La commande suivante donne le bon chemin dans tous les cas :

```bash
ADC_FILE="$(gcloud info --format='value(config.paths.global_config_dir)')/application_default_credentials.json"
echo "$ADC_FILE"
```

Verifier qu'aucune ligne "export GOOGLE_APPLICATION_CREDENTIALS=..." ne traine dans
~/.bashrc, sinon la cle du compte de service revient a chaque nouveau terminal.

Securite : ce fichier donne tous les droits du compte principal. Il ne se colle jamais
dans un chat, un ticket ou un fichier committe. A la fin du lab :
gcloud auth application-default revoke

---

# =========================================================================
# PARTIE B - PHASE 1 : TOUT A LA MAIN (terraform en terminal)
# =========================================================================

## Etape 1 - Preparer les variables

```bash
cd 04_terraform-gke/terraform
cp terraform.tfvars.example terraform.tfvars
nano terraform.tfvars        # renseigner project_id (region et zone si besoin)
```

Valeurs par defaut adaptees au playground :
- region = us-east4 et zone = us-east4-a (le playground n'autorise que des regions US).
  La zone doit appartenir a la region, sinon le plan s'arrete avec un message clair.
- manage_iam = false : le compte principal ne peut pas creer de comptes de service.
  Passer a true uniquement sur un projet ou l'on a les droits d'administration IAM.

## Etape 2 - Authentification

Avec le compte principal, comme decrit en A.3 :

```bash
unset GOOGLE_APPLICATION_CREDENTIALS
gcloud auth application-default login --no-launch-browser
gcloud auth application-default set-quota-project PROJECT_ID
gcloud config set project PROJECT_ID
```

Plus besoin d'activer les API a la main : Terraform le fait (apis.tf).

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
gcloud container clusters get-credentials odoo-cluster --region us-east4 --project PROJECT_ID

kubectl get nodes
```

## Etape 7 - Deployer l'application (suite des Sprints 2 et 3)

On reutilise la config Carvel du Sprint 2. Important : kapp SANS -n. Le namespace
odoo est deja defini dans les manifests ; passer -n ferait echouer le deploiement
(kapp placerait les ressources dans un namespace pas encore cree).

```bash
cd ../../02_02_helm-and-carvel

ytt -f config/ \
  --data-value odoo.image=us-east4-docker.pkg.dev/PROJECT_ID/odoo/odoo-custom \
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

Elle tourne avec le COMPTE PRINCIPAL, comme la Phase 1 : sur le playground, on ne peut
ni creer de compte de service ni donner des roles a celui qui existe. On donne donc a
la pipeline le fichier ADC du compte principal, sous forme de secret GitHub.

## C.0 - Le depot GitHub odoo-infra

Creer un depot vide odoo-infra sur GitHub (prive conseille), puis y pousser le CONTENU
de 04_terraform-gke/ (et non le dossier lui-meme) :

```bash
# depuis la racine du depot odoo-devops
mkdir -p ~/odoo-infra
cp -r 04_terraform-gke/. ~/odoo-infra/
cd ~/odoo-infra

git init -b main
git add .
git status          # verifier : ni terraform.tfvars, ni *.tfstate, ni .terraform/
git commit -m "Infrastructure GKE avec Terraform"
git remote add origin https://github.com/<owner>/odoo-infra.git
git push -u origin main
```

Le premier push declenche la pipeline. Elle echouera tant que C.1 a C.3 ne sont pas
faits : c'est normal, on la relancera ensuite (onglet Actions -> Run workflow).

## C.1 - L'etat partage dans GCS (prealable indispensable)

En pipeline, l'etat ne peut plus etre local : chaque execution repart sinon d'un etat
vide. On le met dans un bucket GCS, cree une seule fois a la main avec le compte
principal, depuis la console Google Cloud (console.cloud.google.com, projet du
playground selectionne en haut) :

1. Menu -> Cloud Storage -> Buckets -> Creer.
2. Nom : PROJECT_ID-tfstate (unique au monde ; le prefixe PROJECT_ID le garantit).
3. Emplacement : type "Region", puis us-east4 (la meme region que le cluster).
4. Classe de stockage : Standard. Controle des acces : Uniforme. Cocher "Empecher
   l'acces public".
5. Protection des donnees : cocher "Gestion des versions des objets" (on garde les
   anciennes versions de l'etat en cas d'erreur).
6. Creer.

Equivalent en ligne de commande (facultatif) :

```bash
gcloud storage buckets create gs://PROJECT_ID-tfstate --location=us-east4
gcloud storage buckets update gs://PROJECT_ID-tfstate --versioning
```

Puis decommenter le bloc backend dans terraform/backend.tf. Le nom du bucket n'y est
pas ecrit (il change a chaque playground) : on le passe a l'init.

Si le cluster a deja ete cree en Phase 1 (etat local), migrer cet etat dans le bucket
AVANT la premiere execution de la pipeline, sinon elle essaiera de tout recreer :

```bash
cd terraform
terraform init -migrate-state -backend-config="bucket=PROJECT_ID-tfstate"
```

Committer et pousser la modification de backend.tf dans odoo-infra.

## C.2 - Les identifiants du compte principal

Le fichier ADC genere en A.3 est celui qu'on donne a la pipeline. C'est la SEULE
etape sans equivalent dans la console : ce fichier ne se cree qu'avec gcloud. On le
fait dans Cloud Shell (bouton ">_" en haut de la console), deja connecte en
cloud_user_p_xxx :

```bash
gcloud auth application-default login --no-launch-browser
# Repondre Y, ouvrir le lien, se connecter en cloud_user_p_xxx, coller le code.
# La commande affiche : "Credentials saved to file: [/tmp/tmp.XXXX/application_default_credentials.json]"
```

Noter le chemin affiche. On recupere ensuite le contenu par l'interface graphique :

1. Dans Cloud Shell, cliquer sur "Ouvrir l'editeur" (Open Editor).
2. Menu File -> Open File, coller le chemin note (/tmp/tmp.XXXX/application_default_credentials.json).
3. Verifier que le fichier contient "type": "authorized_user" et
   "quota_project_id": "PROJECT_ID".
4. Tout selectionner (Ctrl+A), copier (Ctrl+C), puis le coller dans le secret GitHub
   GCP_USER_ADC (C.3). Fermer le fichier sans le modifier.

Autre possibilite : menu "..." de Cloud Shell -> Telecharger, en donnant le meme
chemin. Le fichier arrive sur le PC : le supprimer apres l'avoir colle dans GitHub.

Ne jamais faire de capture d'ecran de ce fichier ni le coller ailleurs que dans
GitHub.

Le fichier contient un refresh_token : la pipeline obtient ainsi des acces temporaires au nom
du compte principal, sans mot de passe.

Pourquoi pas google-github-actions/auth : cette action n'accepte que des cles de
compte de service ou la Workload Identity. La pipeline ecrit donc elle-meme le fichier
dans le runner et positionne GOOGLE_APPLICATION_CREDENTIALS.

## C.3 - Les secrets et variables a configurer

Dans le depot odoo-infra sur github.com : Settings -> Secrets and variables -> Actions.
- Onglet "Secrets" -> "New repository secret" : nom GCP_USER_ADC, coller le contenu du
  fichier, "Add secret".
- Onglet "Variables" -> "New repository variable" : une par ligne du tableau.

| Type     | Nom             | Valeur                                                  |
|----------|-----------------|---------------------------------------------------------|
| Secret   | GCP_USER_ADC    | contenu complet de application_default_credentials.json |
| Variable | GCP_PROJECT_ID  | ex. playground-s-11-xxxx                                |
| Variable | TF_STATE_BUCKET | PROJECT_ID-tfstate (le bucket cree en C.1)              |
| Variable | GCP_REGION      | facultatif, us-east4 par defaut                         |
| Variable | GCP_ZONE        | facultatif, us-east4-a par defaut (dans GCP_REGION)     |

Ou les retrouve-t-on dans la pipeline :
- GCP_USER_ADC est ecrit dans un fichier temporaire, designe par
  GOOGLE_APPLICATION_CREDENTIALS, puis supprime en fin de job.
- GCP_PROJECT_ID, GCP_REGION et GCP_ZONE deviennent TF_VAR_project_id, TF_VAR_region
  et TF_VAR_zone : terraform.tfvars n'etant pas committe, c'est ainsi que Terraform
  recoit ses valeurs. Si on change GCP_REGION, changer aussi GCP_ZONE.
- TF_STATE_BUCKET est passe a terraform init -backend-config="bucket=...".
- manage_iam est force a false (TF_VAR_manage_iam) : le compte principal ne peut pas
  creer de comptes de service.

## C.4 - Le declenchement

- Pull Request qui touche terraform/** : fmt, init, validate, plan. On relit le plan
  dans l'onglet Actions avant de fusionner.
- push sur main : apply automatique.
- workflow_dispatch : relance manuelle depuis l'onglet Actions.

## C.5 - A refaire a chaque nouveau playground

Un playground expire au bout de quelques heures. Le suivant est un NOUVEAU projet avec
un NOUVEL utilisateur : les identifiants et le bucket de l'ancien ne valent plus rien.
A chaque nouveau playground :

1. Regenerer le fichier ADC (C.2) et mettre a jour le secret GCP_USER_ADC.
2. Mettre a jour les variables GCP_PROJECT_ID et TF_STATE_BUCKET (et GCP_REGION /
   GCP_ZONE si la region change).
3. Recreer le bucket d'etat (C.1).
4. Relancer la pipeline (Actions -> Run workflow).

En production, on ne ferait pas ainsi : on utiliserait un compte de service dedie,
authentifie par Workload Identity Federation (sans cle ni refresh token stocke).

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
l'attribution de roles. Verifier que manage_iam = false (valeur par defaut) dans
terraform.tfvars et relancer plan puis apply. Le node pool utilisera le compte de
service par defaut du projet.

### Error 403 sur TOUTES les ressources (reseau, depot d'images, comptes de service)
Terraform tourne sous une identite sans droits, en general la cle du compte de service
cli-service-account-1 designee par GOOGLE_APPLICATION_CREDENTIALS. Verifier :
echo "$GOOGLE_APPLICATION_CREDENTIALS"
Si la variable pointe vers key.json, faire unset GOOGLE_APPLICATION_CREDENTIALS et
s'authentifier avec le compte principal (A.3).

### Error 403 "API has not been used in project ... or it is disabled"
Normalement, apis.tf active les API avant tout le reste. Si l'activation vient d'avoir
lieu, attendre une minute et relancer apply (la propagation peut prendre du temps).
En dernier recours, les activer a la main dans la console : API et services ->
Bibliotheque -> rechercher Compute Engine API, Kubernetes Engine API, Artifact
Registry API -> Activer. Ou en ligne de commande :
gcloud services enable container.googleapis.com compute.googleapis.com artifactregistry.googleapis.com

### Error 403 "Quota exceeded" (CPUS, SSD_TOTAL_GB, IN_USE_ADDRESSES)
Le playground a des quotas faibles. Verifier node_count = 1 et que les noeuds sont bien
dans une seule zone (variable zone). Detruire les clusters d'essais precedents.

### Precondition failed : "La variable zone doit appartenir a la region"
La zone ne correspond pas a la region (ex. region us-central1 avec zone us-east4-a).
Aligner les deux dans terraform.tfvars, ou GCP_REGION / GCP_ZONE en pipeline.

### cat ~/.config/gcloud/application_default_credentials.json : No such file or directory
Cas de Cloud Shell : la configuration gcloud est dans un dossier temporaire
(/tmp/tmp.XXXX/, variable CLOUDSDK_CONFIG). Utiliser le chemin donne par la commande
(A.3) : $(gcloud info --format='value(config.paths.global_config_dir)').
Ce dossier est vide a chaque redemarrage de Cloud Shell : refaire alors
gcloud auth application-default login avant de relancer Terraform en local.

### Pipeline : erreur sur le projet (project vide ou introuvable)
La variable GitHub GCP_PROJECT_ID n'est pas definie (C.3). terraform.tfvars n'est pas
committe, la pipeline ne recoit ses valeurs que par les variables TF_VAR_xxx.

### Pipeline : invalid_grant ou "Token has been expired or revoked"
Le secret GCP_USER_ADC vient d'un ancien playground, ou les ADC ont ete revoquees.
Regenerer le fichier (C.2) et mettre a jour le secret.

### Pipeline : le plan veut recreer un cluster qui existe deja
L'etat de la Phase 1 est reste local. Le migrer dans le bucket (C.1,
terraform init -migrate-state).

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
7. Ou est stockee l'authentification Google (en local et en pipeline), et pourquoi pas
   dans le code ?
8. Pourquoi deploie-t-on l'application avec kapp SANS l'option -n ?
9. Pourquoi la pipeline utilise-t-elle le compte principal plutot qu'un compte de
   service, et que ferait-on en production ?
10. Qu'est-ce qui, cree a la main au Sprint 3, est desormais gere par Terraform ici ?
