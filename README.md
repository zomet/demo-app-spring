# ECS ARM64 — Spring Boot Demo API

Application Spring Boot minimale utilisée pour valider un déploiement sur AWS ECS/Fargate en architecture Linux ARM64.

Elle sert de démonstration applicative pour un template Terraform : construction de l’image, publication dans ECR, déploiement sur Fargate, intégration avec un ALB et consultation des logs CloudWatch.

L’application ne contient aucune logique métier, aucune base de données et aucun secret.

## Stack technique

- Java 21
- Spring Boot 4.1.3
- Spring MVC
- Spring Boot Actuator
- Maven
- Docker multi-stage
- Architecture cible : `linux/arm64`

## Endpoints

| Méthode | Chemin | Description |
|---|---|---|
| `GET` | `/` | Message de démonstration, version applicative et architecture JVM |
| `GET` | `/health` | État de santé Actuator |

Exemple de réponse sur `/` :

```json
{
  "message": "Spring Boot on ECS ARM64",
  "version": "0.2.0",
  "architecture": "aarch64"
}
```

L’ordre des propriétés JSON n’est pas significatif.

Exemple de réponse sur `/health` lorsque l’application est saine :

```json
{
  "status": "UP"
}
```

### Exposition Actuator

Seul l’endpoint Actuator `health` est exposé sur HTTP.

Le chemin de base Actuator est configuré sur `/`, ce qui rend le health accessible à `/health`, et non `/actuator/health`.

Les détails et les composants internes du health ne sont pas publiés. Les endpoints tels que `/env`, `/heapdump` ou `/loggers` ne doivent pas être exposés.

L’application de démonstration ne met pas en place d’authentification.

## Structure du projet

```text
demo-app-spring/
├── pom.xml
├── Dockerfile
├── .dockerignore
├── README.md
└── src/
    ├── main/
    │   ├── java/com/example/demo/
    │   │   └── DemoApplication.java
    │   └── resources/
    │       └── application.yml
    └── test/
        └── java/com/example/demo/
            └── DemoApplicationTests.java
```

## Prérequis

Pour le parcours Docker :

- Docker Desktop démarré ;
- Docker Buildx disponible ;
- accès aux registres d’images et aux dépendances Maven.

Pour publier sur AWS :

- AWS CLI configurée ;
- un repository ECR privé existant ;
- des permissions permettant l’authentification et la publication dans ce repository.

Le parcours documenté utilise un Mac Apple Silicon. La plateforme cible est néanmoins toujours précisée explicitement : `linux/arm64`.

L’installation locale de Java et de Maven n’est pas nécessaire pour construire l’image : la compilation et les tests sont exécutés dans l’étape de build Docker.

## Configuration applicative

Les paramètres principaux sont définis dans :

```text
src/main/resources/application.yml
```

| Paramètre | Valeur |
|---|---|
| Port HTTP | `8080` |
| Version applicative | `0.2.0` |
| Arrêt gracieux | Activé |
| Délai par phase d’arrêt Spring | `20s` |
| Répertoire de travail Tomcat | `/app/tmp/tomcat` |
| Endpoint de santé | `/health` |

### Version applicative

Pour publier une nouvelle version, maintenir la cohérence entre :

1. la version Maven dans `pom.xml` ;
2. `app.version` dans `application.yml` ;
3. le tag de l’image Docker.

Ces valeurs sont actuellement renseignées séparément : elles ne sont pas synchronisées automatiquement.

## Construire l’image ARM64

Exécuter les commandes depuis `demo-app-spring/`.

Vérifier Buildx :

```bash
docker buildx version
```

Construire l’image :

```bash
docker buildx build \
  --platform linux/arm64 \
  --tag ecs-demo-api:0.2.0 \
  --load \
  .
```

Le build exécute :

```bash
mvn --batch-mode --no-transfer-progress clean verify
```

Les tests Maven ne sont pas ignorés.

L’option `--load` charge l’image dans le moteur Docker local. Elle ne publie rien dans ECR.

### Vérifier l’image produite

```bash
docker image inspect ecs-demo-api:0.2.0 \
  --format 'OS={{.Os}} ARCH={{.Architecture}} USER={{.Config.User}}'
```

Résultat attendu :

```text
OS=linux ARCH=arm64 USER=10001:10001
```

### Images de base

Le Dockerfile utilise deux étapes :

| Étape | Image | Rôle |
|---|---|---|
| Build | `maven:3.9-eclipse-temurin-21` | Compilation, tests et packaging |
| Runtime | `eclipse-temurin:21-jre-noble` | Exécution du JAR |

Seul le JAR applicatif est copié dans l’image finale.

Les tags des images de base ne sont pas encore figés par digest. Deux builds effectués à des dates différentes peuvent donc utiliser des images de base différentes.

## Exécuter localement

```bash
docker run \
  --detach \
  --name ecs-demo-spring \
  --platform linux/arm64 \
  --publish 127.0.0.1:8080:8080 \
  --read-only \
  --cap-drop ALL \
  --security-opt no-new-privileges=true \
  --memory 512m \
  --cpus 1 \
  --env 'JAVA_TOOL_OPTIONS=-XX:-UsePerfData -XX:MaxRAMPercentage=60.0 -Djava.io.tmpdir=/app/tmp' \
  ecs-demo-api:0.2.0
```

Le port est publié uniquement sur l’interface locale du poste :

```text
http://localhost:8080
```

### Contraintes appliquées

- Exécution avec l’utilisateur `10001:10001`.
- Racine du conteneur en lecture seule.
- Retrait des capacités Linux.
- Interdiction de gagner de nouveaux privilèges dans ce lancement Docker.
- Mémoire limitée à 512 Mio.
- Heap JVM plafonnée à un pourcentage de la mémoire disponible.
- Répertoire temporaire JVM placé dans `/app/tmp`.

Le paramètre Docker local `--cpus 1` n’est pas un test de performance représentatif de la tâche Fargate configurée à 0,25 vCPU.

### Stockage temporaire

Le Dockerfile prépare `/app/tmp` avec les permissions de l’utilisateur applicatif et déclare :

```dockerfile
VOLUME ["/app/tmp"]
```

Lors du lancement local ci-dessus, Docker crée un volume anonyme pour ce chemin.

Le répertoire accueille notamment :

- les fichiers temporaires Java ;
- les fichiers de travail du serveur Tomcat.

Ce stockage ne doit contenir aucune donnée métier à conserver.

## Tester localement

### Endpoint principal

```bash
curl --include http://localhost:8080/
```

Résultat attendu : `200`, avec la version `0.2.0` et l’architecture `aarch64`.

### État de santé

```bash
curl --include http://localhost:8080/health
```

Résultat attendu :

```text
HTTP/1.1 200
```

```json
{"status":"UP"}
```

### Endpoint Actuator non exposé

```bash
curl --include http://localhost:8080/env
```

Résultat attendu : `404`.

### Consulter les logs

```bash
docker logs --follow ecs-demo-spring
```

Les logs applicatifs sont envoyés vers les sorties standard du conteneur.

### Vérifier l’identité

```bash
docker exec ecs-demo-spring id
```

L’UID attendu est `10001`.

### Vérifier le répertoire temporaire

```bash
docker exec ecs-demo-spring sh -c \
  'touch /app/tmp/write-test && rm /app/tmp/write-test'
```

La commande doit réussir.

À l’inverse, une tentative d’écriture dans la racine non montée doit échouer :

```bash
docker exec ecs-demo-spring sh -c \
  'touch /app/should-not-be-created'
```

### Arrêter et nettoyer

```bash
docker stop --time 30 ecs-demo-spring
docker rm -v ecs-demo-spring
```

L’option `-v` supprime également le volume anonyme associé au conteneur.

L’image Docker reste disponible localement.

## Tests automatisés

Le test `DemoApplicationTests` vérifie le chargement du contexte Spring.

Pour l’exécuter avec un JDK 21 et Maven installés localement :

```bash
mvn clean verify
```

Ce test ne valide pas à lui seul :

- les réponses HTTP ;
- l’architecture de l’image ;
- les permissions du conteneur ;
- le déploiement AWS ;
- le routage ALB ;
- le comportement WAF ;
- l’arrêt gracieux sous charge.

Les vérifications Docker et AWS complètent donc le test de contexte.

## Publier dans Amazon ECR

### 1. Récupérer la destination

Les commandes suivantes supposent l’organisation :

```text
projet/
├── demo-app-spring/
└── infra/sandbox/
```

Depuis `infra/sandbox/`, avec le profil AWS approprié :

```bash
aws sts get-caller-identity
```

Vérifier le compte avant de continuer.

Préparer les variables dans le même terminal :

```bash
REGION="$(terraform output -raw aws_region)"
REPOSITORY_NAME="$(terraform output -raw ecr_repository_name)"
REPOSITORY_URL="$(terraform output -raw ecr_repository_url)"

REGISTRY="${REPOSITORY_URL%%/*}"
IMAGE_TAG="0.2.0"
```

### 2. Authentifier Docker

```bash
aws ecr get-login-password \
  --region "$REGION" \
  | docker login \
      --username AWS \
      --password-stdin "$REGISTRY"
```

Résultat attendu :

```text
Login Succeeded
```

Ne pas poursuivre si l’authentification échoue.

### 3. Taguer et publier

L’image locale doit déjà avoir été construite et testée.

```bash
docker tag \
  "ecs-demo-api:${IMAGE_TAG}" \
  "${REPOSITORY_URL}:${IMAGE_TAG}"
```

La commande suivante effectue réellement la publication dans AWS :

```bash
docker push "${REPOSITORY_URL}:${IMAGE_TAG}"
```

Le repository du projet utilise des tags immuables. Pour une nouvelle image, choisir un nouveau tag plutôt que désactiver cette protection.

### 4. Récupérer le digest

```bash
aws ecr describe-images \
  --region "$REGION" \
  --repository-name "$REPOSITORY_NAME" \
  --image-ids "imageTag=${IMAGE_TAG}" \
  --query 'imageDetails.imageDigest' \
  --output text
```

Le digest attendu commence par :

```text
sha256:
```

Consulter également le résultat du scan de l’image dans ECR. La publication réussie ne signifie pas que l’image est exempte de vulnérabilités.

## Déployer sur ECS/Fargate

L’infrastructure et le déploiement sont gérés dans `infra/sandbox/`, pas dans ce répertoire applicatif.

### Paramètres attendus

| Paramètre | Valeur |
|---|---|
| Architecture | `ARM64` |
| Système | `LINUX` |
| Plateforme Fargate | `1.4.0` |
| CPU de la tâche | `256` — 0,25 vCPU |
| Mémoire de la tâche | `512` Mio |
| Port du conteneur | `8080` |
| Utilisateur | `10001:10001` |
| Racine en lecture seule | Activée |
| Capacités ajoutées | Aucune |
| Capacités retirées | `ALL` |
| Délai de grâce ALB côté ECS | `60` secondes |
| Délai d’arrêt du conteneur | `30` secondes |

Le délai de grâce de 60 secondes concerne le traitement des contrôles de santé par le service ECS pendant le démarrage. Il ne constitue pas un délai fixe avant l’envoi de trafic.

### Volume temporaire requis

La task definition doit déclarer :

```hcl
volume {
  name = "app-tmp"
}
```

Le conteneur doit monter ce volume au même chemin que celui déclaré dans l’image :

```hcl
mountPoints = [
  {
    sourceVolume  = "app-tmp"
    containerPath = "/app/tmp"
    readOnly      = false
  }
]
```

Ce volume est éphémère et propre à la tâche. Il ne remplace ni S3 ni une base de données.

### Options JVM attendues

```text
-XX:-UsePerfData -XX:MaxRAMPercentage=60.0 -Djava.io.tmpdir=/app/tmp
```

### Référence de l’image

La task definition utilise une référence par digest :

```text
<repository-url>@sha256:<digest>
```

Dans `terraform.tfvars`, modifier uniquement la valeur attendue par le template :

```hcl
api_image_digest = "sha256:<digest-reel>"
```

Puis :

```bash
terraform fmt
terraform validate
terraform plan -out=deploy-spring.tfplan
```

Vérifier le plan avant de l’appliquer :

```bash
terraform apply deploy-spring.tfplan
```

Ne pas modifier manuellement l’image dans la console ECS en parallèle de Terraform.

## Valider le déploiement AWS

### Contrôles ECS et ALB

Vérifier :

- le service stabilisé ;
- une tâche en cours d’exécution pour la configuration sandbox ;
- aucune tâche en attente ;
- la cible ALB en état `healthy` ;
- l’absence d’erreur de démarrage dans CloudWatch Logs.

### Appels HTTP

Depuis `infra/sandbox/` :

```bash
ALB_URL="$(terraform output -raw alb_http_url)"

curl --include "$ALB_URL/"
curl --include "$ALB_URL/health"
curl --include "$ALB_URL/env"
```

Résultats attendus :

| Appel | Résultat |
|---|---|
| `/` | `200`, version attendue et architecture `aarch64` |
| `/health` | `200`, statut `UP` |
| `/env` | `404` |

La sandbox limite l’accès à l’ALB à une IPv4 autorisée. Un changement de réseau, de VPN ou d’adresse IP publique peut empêcher les appels.

### Logs CloudWatch

```bash
REGION="$(terraform output -raw aws_region)"
LOG_GROUP="$(terraform output -raw ecs_api_log_group_name)"

aws logs tail "$LOG_GROUP" \
  --region "$REGION" \
  --since 15m \
  --follow
```

### Vérification de convergence

Après stabilisation :

```bash
terraform plan
```

Résultat attendu :

```text
No changes. Your infrastructure matches the configuration.
```

Un remplacement permanent de la task definition à chaque plan doit être corrigé avant de poursuivre les évolutions.

## Publier une nouvelle version

1. Modifier le code.
2. Mettre à jour la version Maven et `app.version`.
3. Construire une nouvelle image ARM64 avec un nouveau tag.
4. Exécuter les tests locaux.
5. Publier l’image dans ECR.
6. Consulter le scan et récupérer le digest.
7. Conserver le digest précédemment déployé.
8. Modifier `api_image_digest` dans Terraform.
9. Lire et appliquer le plan.
10. Vérifier le déploiement, les endpoints, les logs et les alarmes.
11. Confirmer l’absence de changement Terraform résiduel.

## Retour arrière

Pour revenir à une image précédente :

1. Retrouver son digest dans l’historique de déploiement ou ECR.
2. Remettre ce digest dans `api_image_digest`.
3. Générer un nouveau plan Terraform.
4. Vérifier puis appliquer le plan.
5. Contrôler la version retournée par `/`, la santé ALB et les logs.

Cette procédure enregistre une nouvelle révision de task definition utilisant l’ancienne image.

Le rollback suppose que l’image précédente est toujours présente dans ECR et compatible avec la configuration de tâche actuelle.

## Dépannage

| Symptôme | Vérifications prioritaires |
|---|---|
| Port local déjà utilisé | Arrêter l’autre conteneur ou changer le port publié côté Mac |
| Échec de build Maven | Lire la première erreur de compilation, de test ou de résolution des dépendances |
| `exec format error` | Vérifier l’architecture de l’image et de la tâche |
| `Read-only file system` | Identifier le chemin écrit et vérifier le montage `/app/tmp` |
| `Permission denied` dans `/app/tmp` | Vérifier l’UID, les permissions de l’image et le montage ECS |
| Erreur de création du répertoire Tomcat | Vérifier `server.tomcat.basedir` et le volume temporaire |
| Conteneur arrêté avec code `137` | Examiner le motif d’arrêt ECS et la consommation mémoire ; ne pas conclure automatiquement à un dépassement mémoire |
| `CannotPullContainerError` | Vérifier le digest, les droits ECR et le chemin réseau sortant |
| ALB `503` | Vérifier la présence de cibles saines |
| Cible ALB `unhealthy` | Vérifier le port, `/health`, le démarrage et les security groups |
| HTTP `403` | Examiner les logs WAF |
| Réponse avec l’ancienne version | Vérifier la fin du déploiement et les tâches encore actives |

## Limites de la démonstration

- Aucune authentification ni autorisation applicative.
- Aucune base de données.
- Aucun stockage persistant.
- Aucun traitement métier.
- Test automatisé limité au chargement du contexte.
- Aucun test de charge ou objectif de performance validé.
- Images de base non figées par digest.
- Pas de pipeline automatisé de build et de publication.
- Pas de validation complète de sécurité ou de conformité.

La sandbox utilise actuellement HTTP via le nom DNS AWS de l’ALB, avec une restriction d’accès réseau et WAF. Elle ne doit pas transporter de secrets, de données personnelles ou de données métier sensibles.

Cette application est un support de validation technique, pas une API métier prête à être exposée telle quelle en production.
