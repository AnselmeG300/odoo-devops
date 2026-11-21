# Sprint 3 - Pipelines CI/CD avec GitHub Actions

## Competences acquises

- Comprendre la chaine CI/CD : du commit a l'application en production
- Piloter un cluster GKE a la main avec la CLI Google (gcloud) avant d'automatiser
- Construire et pousser une image Odoo personnalisee dans un registry
- Deployer cette image sur GKE avec ytt et kapp (suite du Sprint 2)
- Ecrire des workflows GitHub Actions : jobs, steps, needs, conditions
- Declencher un workflow a la main (workflow_dispatch) et entre deux repos (repository_dispatch)
- Separer le repo applicatif et le repo de deploiement, et les relier par un evenement
- Gerer les secrets et les acces (registry, compte de service Google)

---

## Methodologie du sprint : d'abord a la main, ensuite automatise

Ce sprint se fait en DEUX phases, dans cet ordre. On ne commence pas par la pipeline.

1. Phase 1 - Manuel : on fait chaque etape a la main, dans un terminal, avec gcloud,
   docker, ytt et kapp. On comprend precisement ce qui se passe, objet par objet.
2. Phase 2 - Automatise : on rejoue exactement ces memes etapes dans des workflows
   GitHub Actions. La pipeline ne fait rien de plus que ce qu'on a fait a la main.

Regle : tant qu'une etape n'est pas maitrisee a la main, on ne l'automatise pas.

---

## Arborescence du lab

```
03_cicd-github-actions/
  app-repo/                        Repo applicatif (logique) : construit l'image
    Dockerfile                     Image Odoo + addons maison
    addons/eazy_custom/            Addon de demonstration (justifie une image custom)
    .github/workflows/ci.yml       Pipeline CI : lint, build, push, declenchement CD
  deploy-repo/                     Repo de deploiement (logique) : deploie sur GKE
    config/                        Config Carvel du Sprint 2 (schema + templates)
    values/                        Surcharge prod
    overlays/                      Overlay prod
    .github/workflows/cd.yml       Pipeline CD : render ytt + deploy kapp sur GKE
```

Important : app-repo/ et deploy-repo/ sont deux depots GitHub SEPARES en conditions
reelles. Ici ils sont dans deux sous-dossiers pour tenir dans un seul lab. Quand tu
crees les vrais depots, le CONTENU de chaque sous-dossier devient la racine du depot
(le dossier .github/ doit etre a la racine du depot, sinon GitHub ignore le workflow).

Noms de depots utilises dans les exemples : odoo-app (applicatif) et odoo-deploy
(deploiement).

---

# =========================================================================
# PARTIE A - LES OBJETS ET LES INSTALLATIONS (a lire avant de commencer)
# =========================================================================

## A.1 - Les objets GitHub Actions

Chaque terme ci-dessous est un objet precis. On les retrouvera dans les workflows.

- Workflow : un fichier YAML dans .github/workflows/. Il decrit un pipeline complet.
  Un depot peut en avoir plusieurs (ci.yml, cd.yml).

- Evenement (mot-cle "on") : ce qui declenche le workflow. Exemples : push,
  workflow_dispatch, repository_dispatch. Un workflow peut ecouter plusieurs evenements.

- Job : une unite de travail du workflow, qui tourne sur une machine (runner). Par
  defaut, les jobs d'un workflow s'executent EN PARALLELE.

- needs : rend un job dependant d'un autre. "needs: lint" veut dire que le job ne
  demarre que si le job lint a reussi. C'est ainsi qu'on met les jobs en SEQUENCE.

- Step (etape) : une action unitaire dans un job. Soit une commande shell (run:),
  soit une action reutilisable (uses:). Les steps d'un job s'executent en ordre.

- Runner : la machine qui execute un job. Ici "ubuntu-latest", une VM Linux fournie
  par GitHub, neuve a chaque execution (donc on reinstalle les outils dans le job).

- Action (uses:) : un bloc reutilisable publie par GitHub ou la communaute. Exemples :
  actions/checkout (recupere le code), docker/build-push-action (build une image).

- if (condition) : n'execute un job ou un step que si une expression est vraie.
  Exemple : "if: github.ref == 'refs/heads/main'" limite au deploiement depuis main.

- env : des variables d'environnement, au niveau du workflow, d'un job ou d'un step.

- secrets : des valeurs sensibles stockees dans GitHub (Settings du depot), jamais en
  clair dans le code. On les lit avec ${{ secrets.NOM }}.

- GITHUB_TOKEN : un secret fourni AUTOMATIQUEMENT par GitHub a chaque execution. Il
  donne des droits sur le depot courant (par exemple pousser dans le registry GHCR du
  depot). Il ne permet PAS d'agir sur un autre depot : d'ou le PAT ci-dessous.

- PAT (Personal Access Token) : un jeton personnel que l'on cree soi-meme pour donner
  a un workflow des droits que le GITHUB_TOKEN n'a pas, par exemple declencher un
  workflow dans un AUTRE depot (ici le secret CD_DISPATCH_TOKEN).

- workflow_dispatch : un evenement qui ajoute un bouton "Run workflow" dans l'onglet
  Actions. Il permet de lancer le workflow A LA MAIN, avec des entrees (inputs).

- repository_dispatch : un evenement declenche par un APPEL d'API GitHub. Un depot
  (ou un systeme externe) envoie un evenement nomme, avec des donnees (client-payload).
  GitHub le recoit comme un webhook entrant et demarre le workflow qui l'ecoute. C'est
  ainsi que le repo applicatif declenche le repo de deploiement.

- Webhook : un appel HTTP envoye d'un systeme a un autre pour signaler un evenement.
  repository_dispatch repose sur ce mecanisme : la CI appelle l'API GitHub, GitHub
  livre l'evenement au repo de deploiement.

- Artifact : un fichier produit par un job et conserve, que d'autres jobs peuvent
  telecharger. Ici le job render produit rendered.yaml, le job deploy le recupere.

- permissions : les droits accordes au GITHUB_TOKEN pour un job. Exemple :
  "packages: write" pour autoriser le push dans GHCR.

## A.2 - Les objets Google Cloud (GCP)

- Projet (project) : le conteneur de toutes les ressources Google. Tout est rattache
  a un identifiant de projet (PROJECT_ID). La facturation est au niveau du projet.

- API : chaque service Google doit etre active dans le projet avant usage. Ici on
  active container.googleapis.com (GKE) et artifactregistry.googleapis.com (registry).

- Artifact Registry : le service Google qui stocke les images de conteneurs (et des
  paquets). C'est l'equivalent GCP de GHCR. Une image y a une adresse de la forme
  REGION-docker.pkg.dev/PROJECT_ID/DEPOT/IMAGE:TAG.

- GKE (Google Kubernetes Engine) : le service de cluster Kubernetes manage par Google.
  Un cluster GKE est ce sur quoi kapp deploie.

- Node pool : un groupe de machines (noeuds) du cluster, de meme type. Cree avec le
  cluster, detaille au Sprint 4.

- Ingress Controller (ingress-nginx) : le programme qui APPLIQUE les objets Ingress.
  Un Ingress seul n'est qu'une regle de routage : sans controleur, il n'a pas
  d'adresse et rien n'est expose. Le controleur integre a GKE ne traite que la
  classe "gce" ; notre Ingress utilise ingressClassName: nginx, il faut donc
  installer ingress-nginx. Son Service de type LoadBalancer fait creer par GCP un
  load balancer avec une IP publique : c'est la porte d'entree depuis Internet.

- Compte de service (service account) : un compte NON humain, pour qu'un programme
  (ici la pipeline) agisse sur GCP. Il a une adresse en ...iam.gserviceaccount.com.

- Cle de compte de service : un fichier JSON d'identifiants pour ce compte. On le
  stocke en secret GitHub (GKE_SA_KEY) pour que la CD s'authentifie. A ne jamais
  committer. (Alternative plus sure : Workload Identity Federation, hors scope ici.)

- Role IAM : un ensemble de droits attribue a un compte. Ceux utilises ici :
  - roles/container.developer   : deployer sur GKE (lire/ecrire les objets du cluster)
  - roles/artifactregistry.writer : pousser une image dans Artifact Registry
  - roles/artifactregistry.reader : tirer une image (lecture seule, pour le cluster)

## A.3 - Les installations

Toutes ces installations sont a faire sur la machine qui pilote (ton poste, ou une VM).
Les outils Carvel (ytt, kapp) sont ceux du Sprint 2.

### gcloud (la CLI Google)

```bash
# Debian / Ubuntu
sudo apt-get update && sudo apt-get install -y apt-transport-https ca-certificates gnupg curl
curl https://packages.cloud.google.com/apt/doc/apt-key.gpg | sudo gpg --dearmor -o /usr/share/keyrings/cloud.google.gpg
echo "deb [signed-by=/usr/share/keyrings/cloud.google.gpg] https://packages.cloud.google.com/apt cloud-sdk main" | sudo tee /etc/apt/sources.list.d/google-cloud-sdk.list
sudo apt-get update && sudo apt-get install -y google-cloud-cli

gcloud version
```

### kubectl et le plugin d'authentification GKE

```bash
# kubectl et le plugin requis par GKE, installes via gcloud
gcloud components install kubectl gke-gcloud-auth-plugin --quiet

# Si gcloud a ete installe par apt, les composants passent par apt :
sudo apt-get install -y kubectl google-cloud-cli-gke-gcloud-auth-plugin

kubectl version --client
```

### ytt et kapp (Carvel, comme au Sprint 2)

```bash
curl -sL -o /usr/local/bin/ytt  https://github.com/carvel-dev/ytt/releases/latest/download/ytt-linux-amd64
curl -sL -o /usr/local/bin/kapp https://github.com/carvel-dev/kapp/releases/latest/download/kapp-linux-amd64
chmod +x /usr/local/bin/ytt /usr/local/bin/kapp
ytt version
kapp version
```

### helm (pour installer l'Ingress Controller ingress-nginx)

```bash
curl -fsSL https://raw.githubusercontent.com/helm/helm/main/scripts/get-helm-3 | bash
helm version
```

### docker (pour construire l'image en Phase 1)

```bash
curl -fsSL https://get.docker.com | sudo sh
sudo usermod -aG docker "$USER"   # puis se reconnecter
docker version
```

### hadolint (lint du Dockerfile, utilise aussi par la CI)

```bash
sudo curl -sL -o /usr/local/bin/hadolint https://github.com/hadolint/hadolint/releases/latest/download/hadolint-Linux-x86_64
sudo chmod +x /usr/local/bin/hadolint
hadolint --version
```

---

# =========================================================================
# PARTIE B - PHASE 1 : TOUT A LA MAIN (gcloud, docker, ytt, kapp)
# =========================================================================

Objectif : deployer l'application sur GKE sans aucune pipeline, pour comprendre chaque
etape. On definit d'abord des variables reutilisees dans toutes les commandes.

```bash
export PROJECT_ID="mon-projet-gcp"          # ton identifiant de projet
export REGION="europe-west1"
export CLUSTER="odoo-cluster"
export AR_REPO="odoo"                         # nom du depot Artifact Registry
export IMAGE="$REGION-docker.pkg.dev/$PROJECT_ID/$AR_REPO/odoo-custom"
export TAG="v1"
```

## Etape 1 - S'authentifier et choisir le projet

```bash
gcloud auth login                      # ouvre le navigateur, connexion a ton compte
gcloud config set project "$PROJECT_ID"
gcloud config set compute/region "$REGION"
```

## Etape 2 - Activer les API necessaires

```bash
gcloud services enable container.googleapis.com artifactregistry.googleapis.com
```

## Etape 3 - Creer le depot d'images (Artifact Registry)

```bash
gcloud artifacts repositories create "$AR_REPO" \
  --repository-format=docker \
  --location="$REGION" \
  --description="Images Odoo EAZY"

# Autoriser docker a pousser vers cette region
gcloud auth configure-docker "$REGION-docker.pkg.dev"
```

## Etape 4 - Construire et pousser l'image Odoo personnalisee

```bash
cd app-repo
docker build -t "$IMAGE:$TAG" .
docker push "$IMAGE:$TAG"
cd ..
```

Verifier que l'image est bien en ligne :

```bash
gcloud artifacts docker images list "$REGION-docker.pkg.dev/$PROJECT_ID/$AR_REPO"
```

## Etape 5 - Creer le cluster GKE

```bash
gcloud container clusters create "$CLUSTER" \
  --region="$REGION" \
  --num-nodes=1 \
  --machine-type=e2-standard-2 \
  --release-channel=regular
```

Note : cette commande cree un cluster standard. La creation detaillee de
l'infrastructure (VPC, node pools, IAM) avec Terraform est le sujet du Sprint 4. Ici,
on cree un cluster simple a la main pour pouvoir deployer.

## Etape 6 - Recuperer les acces au cluster

```bash
gcloud container clusters get-credentials "$CLUSTER" --region="$REGION"

# Verifier la connexion (c'est ici qu'on utilise kubectl)
kubectl get nodes
```

## Etape 7 - Installer l'Ingress Controller (ingress-nginx)

Sans cette etape, l'Ingress odoo-ingress reste sans adresse : l'application n'est
joignable que depuis l'interieur du cluster (les Services sont en ClusterIP).

```bash
helm upgrade --install ingress-nginx ingress-nginx \
  --repo https://kubernetes.github.io/ingress-nginx \
  --version 4.12.1 \
  --namespace ingress-nginx --create-namespace \
  --wait --timeout 5m

# Attendre que GCP attribue l'IP publique au load balancer (colonne EXTERNAL-IP)
kubectl get svc -n ingress-nginx ingress-nginx-controller -w
```

Points a retenir :
- `upgrade --install` est idempotent : relancer la commande ne casse rien.
- `--version` fige la version du chart (reproductible). Lister les versions
  disponibles : `helm search repo ingress-nginx --versions` (apres
  `helm repo add ingress-nginx https://kubernetes.github.io/ingress-nginx`).
- `--wait` attend que le controleur soit pret : son webhook d'admission doit
  repondre AVANT que kapp ne cree l'Ingress, sinon kapp echoue.
- Le nom du namespace (ingress-nginx) n'est pas libre : la NetworkPolicy
  odoo-netpol (config/05-governance.yaml) autorise justement ce namespace.
- Le projet ingress-nginx est en fin de maintenance (annonce de la communaute
  Kubernetes). Il reste valable pour ce lab ; la cible a terme est la Gateway API
  (par exemple le GKE Gateway Controller).

Le controleur est une brique d'infrastructure du cluster, installee une fois,
comme le cluster lui-meme. Il n'appartient pas a l'application kapp "odoo".

## Etape 8 - Deployer avec ytt et kapp (suite directe du Sprint 2)

```bash
cd deploy-repo

# Rendre la config Carvel en injectant l'image construite a l'etape 4
ytt -f config/ \
  --data-value odoo.image="$IMAGE" \
  --data-value odoo.tag="$TAG" \
  > rendered.yaml

# Verifier l'image qui sera deployee
grep "image:" rendered.yaml | grep odoo

# Deployer l'application sur GKE. Pas de -n : le namespace odoo est cree par
# rendered.yaml ; kapp stocke l'etat de l'application dans le namespace "default".
kapp deploy -a odoo -f rendered.yaml
cd ..
```

Pourquoi pas de `-n odoo` sur kapp :
- l'option -n de kapp ne designe PAS le namespace des objets deployes (il est deja
  ecrit dans chaque manifest), mais celui ou kapp range l'etat de l'application
  (une ConfigMap "odoo") ;
- sur un cluster neuf, le namespace odoo n'existe pas encore au moment ou kapp veut y
  ecrire cet etat : erreur `namespaces "odoo" not found`. Sans -n, kapp utilise
  "default", qui existe toujours, puis cree odoo depuis rendered.yaml ;
- regle de coherence : TOUTES les commandes kapp (deploy, inspect, delete) doivent
  utiliser le meme namespace d'etat. Ici : jamais de -n. Une commande avec -n odoo
  ne retrouverait pas l'application, ou en creerait une seconde en conflit.

Supprimer l'application (tous ses objets, y compris le namespace odoo) :
`kapp delete -a odoo`

## Etape 9 - Verifier le deploiement et l'acces depuis Internet

```bash
kubectl get pods -n odoo -w         # attendre odoo et postgresql en Running 2/2
kapp inspect -a odoo --tree

# L'Ingress doit afficher l'IP publique du load balancer dans ADDRESS
kubectl get ingress -n odoo
export LB_IP=$(kubectl get svc -n ingress-nginx ingress-nginx-controller \
  -o jsonpath='{.status.loadBalancer.ingress[0].ip}')
echo "$LB_IP"
```

Acceder a Odoo :
- En lab (environment: lab), la regle Ingress sans host est generee :
  `http://$LB_IP/` fonctionne directement depuis un navigateur.
- Par nom d'hote : odoo.lab.local n'est pas un vrai domaine. Ajouter la ligne
  `<LB_IP> odoo.lab.local` au fichier hosts du poste (/etc/hosts, ou
  C:\Windows\System32\drivers\etc\hosts sous Windows).
- En prod : creer un enregistrement DNS A odoo.monentreprise.com -> LB_IP. La regle
  sans host n'existe pas en prod, seul le nom de domaine fonctionne.

Attention : l'application est alors publique, en HTTP sans TLS. Le gestionnaire de
bases d'Odoo (/web/database/manager) est lui aussi joignable : definir un
admin_passwd fort (ou list_db = False) avant d'exposer durablement. Le TLS
(cert-manager + Let's Encrypt) viendra dans un sprint ulterieur.

A ce stade, tout a ete fait a la main. On sait exactement ce que la pipeline devra
faire. On peut automatiser.

---

# =========================================================================
# PARTIE C - PHASE 2 : AUTOMATISATION (GitHub Actions)
# =========================================================================

La pipeline rejoue la Phase 1 : construire l'image (CI), puis rendre et deployer (CD).
On la coupe en deux depots relies par un evenement, exactement comme dans l'entreprise.

## C.1 - Architecture a deux depots

```
   Developpeur
       |
       | git push (branche de travail, puis main)
       v
  +-----------------------+        repository_dispatch (webhook)     +------------------------+
  |  Repo applicatif      |  ------------------------------------->  |  Repo de deploiement   |
  |  odoo-app             |        event: new-image                  |  odoo-deploy           |
  |                       |        payload: image + tag              |                        |
  |  ci.yml :             |                                          |  cd.yml :              |
  |   lint -> build ->    |                                          |   render (ytt) ->      |
  |   push -> trigger     |                                          |   deploy (kapp) -> GKE |
  +-----------------------+                                          +------------------------+
```

Pourquoi deux depots : le code applicatif et la configuration de deploiement ont des
cycles de vie differents. On peut redeployer sans rebuild, et versionner la config a
part. C'est l'organisation retenue dans l'entreprise d'Ulrich.

## C.2 - Pipeline CI (odoo-app/.github/workflows/ci.yml)

Trois jobs en sequence grace a needs :

- lint : verifie le Dockerfile (hadolint).
- build : needs lint. Calcule le tag (SHA du commit), se connecte au registry,
  construit l'image. Le push n'a lieu que sur main (push: ${{ github.ref == main }}).
  Sur une branche feature/**, l'image est construite mais PAS poussee (branche de travail).
- trigger-deploy : needs build, et if main seulement. Envoie un repository_dispatch au
  depot odoo-deploy, avec l'image et le tag en payload.

Points a retenir dans ce workflow :
- outputs : le job build expose image_tag, reutilise par trigger-deploy.
- permissions packages: write : donne au GITHUB_TOKEN le droit de pousser dans GHCR.
- secrets.CD_DISPATCH_TOKEN : un PAT, car le GITHUB_TOKEN ne peut pas agir sur un autre depot.

## C.3 - Pipeline CD (odoo-deploy/.github/workflows/cd.yml)

Deux declencheurs :
- repository_dispatch (type new-image) : automatique, envoye par la CI.
- workflow_dispatch : manuel, avec des inputs (image, tag, environment lab ou prod).

Deux jobs en sequence grace a needs :
- render : resout les entrees (selon que l'on vient du dispatch ou du lancement manuel),
  installe ytt, rend la config Carvel en injectant image et tag, et publie rendered.yaml
  comme artefact. En environnement prod, il ajoute values-prod.yaml et l'overlay.
- deploy : needs render. Telecharge l'artefact, installe kapp, configure l'acces au
  cluster, verifie qu'ingress-nginx est present (et l'installe avec helm s'il manque),
  puis kapp deploy -a odoo, sans -n (meme commande qu'a l'Etape 8 : le namespace odoo
  est cree par rendered.yaml, l'etat kapp est range dans "default").

L'acces au cluster se fait selon l'un de deux modes, choisis automatiquement :
- mode kubeconfig, si le secret KUBE_CONFIG existe : un kubeconfig portant le jeton
  d'un ServiceAccount KUBERNETES. Aucun droit IAM Google n'est necessaire. C'est le
  mode a utiliser quand l'IAM du projet est verrouille (projets bac a sable).
- mode gcloud, sinon : cle de compte de service GOOGLE (GKE_SA_KEY), puis
  get-gke-credentials. Il exige container.clusters.get cote IAM Google.

Un secret ne peut pas etre teste dans un "if:" GitHub Actions : un premier step lit
KUBE_CONFIG et expose le mode choisi en output (steps.access.outputs.mode), que les
steps suivants testent.

## C.4 - Les secrets a configurer

Les secrets se configurent dans chaque depot GitHub :
Settings -> Secrets and variables -> Actions -> New repository secret.
Un secret est chiffre, masque dans les logs (remplace par ***) et jamais relisible
apres enregistrement : en cas de doute sur une valeur, on la remplace.

### Vue d'ensemble

| Depot | Secret | Contenu | Utilise par |
|---|---|---|---|
| odoo-app | CD_DISPATCH_TOKEN | PAT GitHub ayant acces a odoo-deploy | job trigger-deploy (ci.yml) |
| odoo-app | (aucun autre) | GITHUB_TOKEN est fourni automatiquement | push dans GHCR |
| odoo-deploy | KUBE_CONFIG | kubeconfig du ServiceAccount Kubernetes github-deployer | mode kubeconfig |
| odoo-deploy | GKE_SA_KEY | cle JSON complete du compte de service Google | mode gcloud |
| odoo-deploy | GKE_CLUSTER | nom du cluster (ex. odoo-cluster) | mode gcloud |
| odoo-deploy | GKE_LOCATION | region ou zone du cluster (ex. europe-west1) | mode gcloud |

Dans odoo-deploy, il faut SOIT KUBE_CONFIG, SOIT le trio GKE_SA_KEY / GKE_CLUSTER /
GKE_LOCATION. Si KUBE_CONFIG est defini, il est prioritaire et les trois autres sont
ignores.

Lequel choisir ?
- Tu peux accorder des roles IAM sur le projet -> mode gcloud (C.5), plus proche de
  la production : identite Google, droits geres dans IAM.
- Tu ne peux pas (erreur "Policy update access denied" sur add-iam-policy-binding,
  ou "required container.clusters.get permission" dans la CD) -> mode kubeconfig.

Pourquoi pas de secret pour le registry : la CI pousse dans GHCR (ghcr.io) avec le
GITHUB_TOKEN, cree automatiquement par GitHub a chaque execution et valable
uniquement pour GitHub. Le job build declare "permissions: packages: write" pour
l'autoriser a pousser. Ce jeton ne donne AUCUN acces a Google : pousser dans Artifact
Registry demanderait une identite Google (voir la note en fin de C.5).

### odoo-app : CD_DISPATCH_TOKEN

Le GITHUB_TOKEN ne donne des droits que sur le depot COURANT : il ne peut pas
declencher un workflow dans odoo-deploy. Il faut un Personal Access Token (PAT).

Option recommandee, PAT fine-grained (droits limites a un seul depot) :
1. GitHub -> Settings (du profil) -> Developer settings -> Personal access tokens ->
   Fine-grained tokens -> Generate new token.
2. Resource owner : ton compte. Repository access : Only select repositories ->
   odoo-deploy.
3. Permissions -> Repository permissions -> Contents : Read and write
   (requis par l'API repository_dispatch).
4. Expiration : la plus courte compatible avec le lab (ex. 30 jours).
5. Copier le jeton (affiche une seule fois) dans le secret CD_DISPATCH_TOKEN de odoo-app.

Alternative, PAT classic : scope "repo". Plus simple, mais il donne acces a TOUS tes
depots : a eviter hors lab.

### odoo-deploy : GKE_CLUSTER et GKE_LOCATION

```bash
gcloud container clusters list
# NAME          LOCATION      ...
# odoo-cluster  europe-west1  ...
```

- NAME     -> GKE_CLUSTER
- LOCATION -> GKE_LOCATION (reprendre la valeur exacte : region "europe-west1" ou
  zone "europe-west1-b" selon la facon dont le cluster a ete cree).

Ce ne sont pas des valeurs sensibles : elles pourraient etre des "Variables" GitHub
(onglet Variables, lues via vars.X) plutot que des secrets. Le workflow les lit en
secrets.X : si tu les passes en variables, adapter cd.yml en consequence.

### odoo-deploy : GKE_SA_KEY

La cle JSON du compte de service cree en C.5. Coller le fichier ENTIER, de la
premiere accolade { a la derniere }.

Regles de securite :
- ne jamais committer la cle, ni la coller dans un ticket, un chat ou une capture ;
- supprimer le fichier local juste apres l'avoir enregistree dans GitHub ;
- en cas de fuite : supprimer la cle cote Google, en generer une nouvelle, puis
  mettre a jour le secret :

```bash
gcloud iam service-accounts keys list --iam-account="$SA_EMAIL"
gcloud iam service-accounts keys delete <KEY_ID> --iam-account="$SA_EMAIL"
```

Projet bac a sable (playground-s-...) :
- le projet est recree regulierement : le compte de service, la cle et souvent le
  cluster disparaissent avec lui. Mettre alors a jour les secrets de odoo-deploy ;
- un compte de service fourni par le bac a sable (ex. cli-service-account-1) n'a
  souvent AUCUN role, et ton compte ne peut pas lui en donner : passer au mode
  kubeconfig (sous-section suivante) ;
- si la creation de cle est refusee (constraints/iam.disableServiceAccountKeyCreation),
  meme conclusion : mode kubeconfig.

### odoo-deploy : KUBE_CONFIG (mode kubeconfig, sans IAM Google)

Principe : on cree dans le cluster une identite Kubernetes (ServiceAccount)
dediee a GitHub, on lui donne des droits par RBAC Kubernetes, et on fournit a la CD
un kubeconfig qui s'authentifie avec son jeton. L'API Kubernetes de GKE accepte ce
jeton directement : Google IAM n'intervient pas.

Ne PAS utiliser son propre kubeconfig (celui de gcloud get-credentials) : il
s'authentifie avec TON compte Google via gke-gcloud-auth-plugin. Il ne fonctionne pas
sur un runner GitHub, et il exposerait ton identite.

Pre-requis : un kubectl deja connecte au cluster avec ton compte (Etape 6).

```bash
# 1. L'identite Kubernetes de la CD
kubectl create serviceaccount github-deployer -n kube-system

# 2. Ses droits. cluster-admin pour rester simple en bac a sable : kapp gere aussi
#    le Namespace (objet cluster-scoped) et la CD peut installer ingress-nginx.
#    Hors lab : un ClusterRole limite aux objets reellement deployes.
kubectl create clusterrolebinding github-deployer \
  --clusterrole=cluster-admin --serviceaccount=kube-system:github-deployer

# 3. Un jeton longue duree rattache au ServiceAccount (Secret de type
#    service-account-token : Kubernetes y ecrit le jeton automatiquement)
kubectl apply -f - <<'EOF'
apiVersion: v1
kind: Secret
metadata:
  name: github-deployer-token
  namespace: kube-system
  annotations:
    kubernetes.io/service-account.name: github-deployer
type: kubernetes.io/service-account-token
EOF

# 4. Construire le kubeconfig : adresse de l'API + certificat du cluster + jeton
SERVER=$(kubectl config view --minify -o jsonpath='{.clusters[0].cluster.server}')
CA=$(kubectl config view --raw --minify -o jsonpath='{.clusters[0].cluster.certificate-authority-data}')
TOKEN=$(kubectl get secret github-deployer-token -n kube-system -o jsonpath='{.data.token}' | base64 -d)

cat > github-kubeconfig.yaml <<EOF
apiVersion: v1
kind: Config
clusters:
- name: gke
  cluster:
    server: $SERVER
    certificate-authority-data: $CA
users:
- name: github-deployer
  user:
    token: $TOKEN
contexts:
- name: gke
  context: {cluster: gke, user: github-deployer}
current-context: gke
EOF

# 5. Tester SANS gcloud : doit lister les noeuds
KUBECONFIG=github-kubeconfig.yaml kubectl get nodes

# 6. Enregistrer le secret, puis supprimer le fichier local
gh secret set KUBE_CONFIG --repo <owner>/odoo-deploy < github-kubeconfig.yaml
rm -f github-kubeconfig.yaml
```

Sans la CLI gh : coller le contenu complet de github-kubeconfig.yaml dans un secret
KUBE_CONFIG (Settings -> Secrets and variables -> Actions).

Points de vigilance :
- Ce jeton donne un acces administrateur au cluster et n'expire pas : il ne doit
  jamais etre commite ni partage.
- Revocation immediate (fuite, fin du lab) : supprimer le Secret. Le jeton devient
  invalide aussitot.
  `kubectl delete secret github-deployer-token -n kube-system`
- Le kubeconfig vise UN cluster precis (adresse + certificat). Si le cluster est
  recree (nouveau bac a sable), refaire les etapes 1 a 6.
- L'API du cluster doit etre joignable depuis Internet (endpoint public, comportement
  par defaut du cluster cree a l'Etape 5) : les runners GitHub ne sont pas dans ton
  reseau Google.

### Enregistrer les secrets en ligne de commande (optionnel)

Avec la CLI GitHub (gh auth login au prealable). Les valeurs sont lues sur l'entree
standard ou depuis un fichier, elles n'apparaissent donc pas dans l'historique shell :

```bash
# odoo-app
gh secret set CD_DISPATCH_TOKEN --repo <owner>/odoo-app      # coller le PAT puis Entree

# odoo-deploy
gh secret set GKE_SA_KEY   --repo <owner>/odoo-deploy < key.json && rm -f key.json
gh secret set GKE_CLUSTER  --repo <owner>/odoo-deploy --body "odoo-cluster"
gh secret set GKE_LOCATION --repo <owner>/odoo-deploy --body "europe-west1"

# Verifier (seuls les noms sont affiches, jamais les valeurs)
gh secret list --repo <owner>/odoo-app
gh secret list --repo <owner>/odoo-deploy
```

### Reglages GitHub a verifier (pas des secrets, mais bloquants)

- Nom du depot de deploiement : la CI vise <owner>/odoo-deploy. Le nom doit etre
  exact, sous le meme proprietaire que odoo-app.
- Workflow permissions (Settings -> Actions -> General) : si l'organisation impose
  la lecture seule, le "packages: write" du job build est refuse (push GHCR en echec).
- Visibilite de l'image GHCR : un package GHCR est PRIVE par defaut, et le cluster
  n'a aucun identifiant GHCR (pas d'imagePullSecrets). Apres le premier push sur
  main : profil GitHub -> Packages -> odoo-custom -> Package settings ->
  Change visibility -> Public. Sinon le pod odoo reste en ImagePullBackOff.
- Nom d'image en minuscules : Docker refuse les majuscules. La CI convertit le
  proprietaire GitHub (ex. AnselmeG300 -> anselmeg300) avant de construire le nom
  de l'image ; l'input "image" du lancement manuel de la CD doit aussi etre en
  minuscules.

## C.5 - Preparer le compte de service Google (une fois, mode gcloud uniquement)

Ces commandes creent le compte que la CD utilisera en mode gcloud, avec juste les
droits necessaires. Inutile en mode kubeconfig (secret KUBE_CONFIG, voir C.4).

```bash
export SA_NAME="gh-deployer"
export SA_EMAIL="$SA_NAME@$PROJECT_ID.iam.gserviceaccount.com"

# 1. Creer le compte de service
gcloud iam service-accounts create "$SA_NAME" \
  --display-name="GitHub Actions deployer"

# Compte deja fourni par un bac a sable ? Verifier ses roles au lieu d'en creer un :
#   gcloud projects get-iam-policy "$PROJECT_ID" --flatten="bindings[].members" \
#     --filter="bindings.members:<email-du-compte>" --format="value(bindings.role)"
# Il faut container.developer (ou container.admin / editor / owner).

# 2. Lui donner les droits : deployer sur GKE + lire les images
gcloud projects add-iam-policy-binding "$PROJECT_ID" \
  --member="serviceAccount:$SA_EMAIL" --role="roles/container.developer"
gcloud projects add-iam-policy-binding "$PROJECT_ID" \
  --member="serviceAccount:$SA_EMAIL" --role="roles/artifactregistry.reader"

# Note ingress-nginx : son installation cree des objets a l'echelle du cluster
# (ClusterRole, ClusterRoleBinding, IngressClass, webhook). roles/container.developer
# ne le permet PAS. La CD se contente donc de verifier que le controleur est present
# et ne l'installe que s'il manque. Deux options :
#   - (recommande) installer ingress-nginx une fois a la main (Etape 7) :
#     container.developer suffit alors a la CD ;
#   - ou donner roles/container.admin au compte pour que la CD l'installe elle-meme
#     (plus de droits pour une cle stockee dans GitHub : a eviter hors lab).

# 3. Generer la cle JSON a coller dans le secret GKE_SA_KEY
gcloud iam service-accounts keys create key.json --iam-account="$SA_EMAIL"
# -> copier le contenu de key.json dans le secret GitHub GKE_SA_KEY, puis supprimer le fichier
rm -f key.json
```

Note registry dans la CI automatisee : la CI pousse ici dans GHCR (ghcr.io), zero
configuration avec le GITHUB_TOKEN. En Phase 1 manuelle, on a pousse dans Artifact
Registry (Google). Les deux approches sont montrees volontairement. Pour tout faire
chez Google, il faudrait une identite Google dans la CI (le GITHUB_TOKEN n'y donne
aucun acces) : compte de service avec roles/artifactregistry.writer, sa cle en secret
de odoo-app, connexion docker/login-action avec username "_json_key", et adaptation de
env.REGISTRY et du nom d'image calcule dans le step "meta". Avantage : le cluster tire
alors les images du meme projet sans qu'elles soient publiques.

## C.6 - Derouler la pipeline

```bash
# 1. Sur une branche de travail : build sans deploiement
git checkout -b feature/test-ci
git commit --allow-empty -m "test CI sur branche de travail"
git push origin feature/test-ci
# -> onglet Actions : lint + build passent, pas de push, pas de deploiement

# 2. Sur main : build + push + declenchement du deploiement
git checkout main
git commit --allow-empty -m "release"
git push origin main
# -> odoo-app deploie l'evenement, odoo-deploy se declenche et deploie sur GKE

# 3. Deploiement manuel (sans rebuild) : onglet Actions de odoo-deploy
#    -> Run workflow -> saisir image, tag, environment (lab ou prod)
```

---

## Sprint 2 vs Sprint 3

| Sprint 2 (deploiement a la main) | Sprint 3 (CI/CD) |
|----------------------------------|------------------|
| ytt et kapp lances manuellement | memes commandes, jouees par les pipelines |
| Image odoo:19.0 standard | image Odoo personnalisee construite par la CI |
| Un seul endroit, un seul geste | deux depots relies par repository_dispatch |
| Pas de trace des executions | historique complet dans l'onglet Actions |

## Ce que ca prepare

- Sprint 4 : l'infrastructure GKE (VPC, node pools, IAM) avec Terraform, au lieu de la
  creation a la main de l'etape 5.
- Sprint 6 : le GitOps avec kapp-controller. La pipeline poussera l'etat desire, le
  cluster se reconciliera tout seul, au lieu d'un kapp deploy lance par la CD.

---

## Depannage

### Le workflow ne se declenche pas
Verifier que le dossier .github/workflows/ est a la RACINE du depot GitHub, pas dans un
sous-dossier. Verifier aussi le nom de la branche dans la section on: push.

### repository_dispatch sans effet
Le PAT (CD_DISPATCH_TOKEN) doit avoir le droit "repo" sur odoo-deploy, et le nom du
depot cible (repository:) doit etre exact. L'erreur est souvent un 404 silencieux.

### denied: permission_denied sur le push d'image (GHCR)
Le job build doit avoir permissions: packages: write, et l'image doit etre prefixee par
ghcr.io/OWNER.

### repository name must be lowercase
Le nom d'image contient des majuscules. La CI le convertit deja en minuscules ; pour un
lancement manuel de la CD, saisir l'input image en minuscules.

### ImagePullBackOff sur le pod odoo (image ghcr.io)
Le package GHCR est prive par defaut et le cluster n'a pas d'identifiant GHCR. Le
rendre public (voir C.4, Reglages GitHub a verifier).

### get-gke-credentials echoue : required "container.clusters.get" permission(s)
Mode gcloud uniquement. Dans l'ordre :
1. GKE_CLUSTER et GKE_LOCATION doivent etre EXACTEMENT les colonnes NAME et LOCATION
   de `gcloud container clusters list` (un cluster introuvable donne la meme erreur).
2. Le cluster doit etre dans le projet de la cle (champ project_id du JSON).
3. Le compte de service doit avoir roles/container.developer (ou plus) :
   `gcloud projects get-iam-policy <PROJET> --flatten="bindings[].members" --filter="bindings.members:<email>" --format="value(bindings.role)"`
Si tu ne peux pas lui donner ce role ("Policy update access denied"), passer au mode
kubeconfig (C.4, secret KUBE_CONFIG).

### error: You must be logged in to the server (Unauthorized) - mode kubeconfig
Le jeton de KUBE_CONFIG n'est plus valide : Secret github-deployer-token supprime,
ou cluster recree. Refaire la procedure KUBE_CONFIG (C.4) et remplacer le secret.

### Unable to connect to the server / i/o timeout - mode kubeconfig
L'API du cluster n'est pas joignable depuis GitHub : endpoint prive ou "authorized
networks" active sur le cluster. Verifier l'adresse server: du kubeconfig.

### L'Ingress n'a pas d'ADDRESS / l'application n'est pas joignable
ingress-nginx n'est pas installe ou pas pret : `kubectl get pods -n ingress-nginx`
et `kubectl get ingressclass` (une classe "nginx" doit exister). Refaire l'Etape 7.
Si EXTERNAL-IP reste en `<pending>`, attendre 1 a 2 minutes (creation du load
balancer GCP) puis `kubectl describe svc -n ingress-nginx ingress-nginx-controller`.

### failed calling webhook "validate.nginx.ingress.kubernetes.io"
kapp a cree l'Ingress avant que le controleur soit pret. Relancer le deploiement une
fois les pods ingress-nginx en Running (c'est le role du --wait de helm).

### La CD echoue sur l'installation d'ingress-nginx (forbidden ... clusterroles)
Le compte de service n'a que roles/container.developer : installer ingress-nginx une
fois a la main (Etape 7), ou lui accorder roles/container.admin (voir C.5). En mode
kubeconfig, verifier que le ClusterRoleBinding github-deployer existe (cluster-admin).

### kapp: Error: namespaces "odoo" not found
La commande kapp contient -n odoo : kapp tente alors d'enregistrer l'etat de
l'application dans ce namespace, qui n'existe pas encore sur un cluster neuf. Lancer
kapp SANS -n (le namespace est cree par rendered.yaml), comme dans cd.yml.

### kapp: Error: Asking for confirmation
En CI, kapp doit tourner avec --yes (non interactif). C'est deja le cas dans cd.yml.

---

## Questions de validation

1. Quelle est la difference entre un job et un step ?
2. Comment met-on deux jobs en sequence plutot qu'en parallele ?
3. A quoi sert "if: github.ref == 'refs/heads/main'" sur le job de deploiement ?
4. Pourquoi une branche feature/** construit l'image mais ne la pousse pas ?
5. Quelle est la difference entre workflow_dispatch et repository_dispatch ?
6. Pourquoi le GITHUB_TOKEN ne suffit-il pas pour declencher le depot de deploiement ?
7. Comment l'image construite par la CI arrive-t-elle jusqu'a la commande ytt de la CD ?
8. Pourquoi passe-t-on rendered.yaml par un artefact entre les jobs render et deploy ?
9. Quels roles IAM le compte de service de deploiement doit-il avoir, et pourquoi ?
10. Qu'est-ce qui, dans ce sprint, sera remplace par Terraform (Sprint 4) et par le
    kapp-controller (Sprint 6) ?
