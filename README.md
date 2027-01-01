# Infrastruktura

OpenTofu stawia lokalnie bucket S3, klaster EKS i REST API Gateway na [Floci](https://floci.io/). Floci udaje AWS na `http://localhost:4566`, a klaster EKS to kontener k3s.

OpenTofu kończy się na klastrze. Nie tworzy Deploymentów, obrazów ani Argo CD. `tofu destroy` kasuje cały kontener k3s, więc wszystko, co zostało dołożone ręcznie albo przez GitOps, znika razem z nim.

## Co powstaje

Przy `environment = local` i `enable_eks = true`:

| Zasób               | Nazwa                              | Po co                                                           |
| ------------------- | ---------------------------------- | --------------------------------------------------------------- |
| Bucket S3           | `platforma-local`                  | Pliki. We Floci to lokalna atrapa.                              |
| Rola IAM            | `platforma-local-cluster`          | Floci odrzuca `CreateCluster`, jeśli rola jeszcze nie istnieje. |
| VPC i dwie podsieci | `10.0.0.0/16`, strefy `a` i `b`    | Provider `aws_eks_cluster` wymaga podsieci. Sieć jest pusta.    |
| Klaster EKS         | `platforma-local`, Kubernetes 1.31 | API na `https://localhost:<port>` (zakres 6500–6599).           |
| REST API Gateway    | `platforma-local`, stage `local`   | Krótkie żądania HTTP, integracja `HTTP_PROXY` do backendu.      |
| Klucz KMS           | `alias/platforma-local-vault`      | Vault odblokowuje się nim po restarcie. Powstaje razem z EKS.   |

Na `dev` klaster i brama są wyłączone (`enable_eks = false`, `enable_api_gateway = false`), żeby apply nie zakładał prawdziwego EKS ani API Gateway w AWS.

Floci przekazuje ruch przez `HTTP_PROXY` (nagłówki `Authorization`, `Cookie` i `Set-Cookie` dochodzą do usługi). WAF jest tylko na prawdziwym AWS, bo Floci nie ocenia jego reguł. Krótki adres jest w outputcie `api_gateway_domain_url`: `http://api.localhost.floci.io:4566`. Domena jest zmapowana na stage `local`, więc ścieżka to od razu `/api/v1/...`. Bez tej domeny zostaje `api_gateway_local_url` (`http://localhost:4566/restapis/<id>/local/_user_request_/`). Backend z kontenera Floci nie jest na `localhost` hosta; w pliku local jest `http://host.docker.internal:3000`.

## Narzędzia

Wersje trzyma [mise](https://mise.jdx.dev/), plik `mise.toml`: OpenTofu i AWS CLI. Dodatkowo potrzebne są Docker, `kubectl` i działający daemon Dockera. Floci w trybie realnym uruchamia k3s przez socket Dockera.

```bash
mise install
```

## Floci

Emulator leży w katalogu `infra-local-emulator`.

```bash
cd infra-local-emulator
docker compose up -d
```

Compose publikuje port `4566` i montuje `/var/run/docker.sock`. Bez socketa Floci nie wystartuje kontenera k3s.

## Plik środowiska

`infra/envs/*.tfvars` jest w `.gitignore`. Lokalny plik wygląda tak:

```hcl
environment        = "local"
project            = "platforma"
aws_region         = "eu-central-1"
force_destroy      = true
aws_s3_endpoint    = "http://localhost:4566"
s3_use_path_style  = true
skip_aws_checks    = true
aws_access_key     = "test"
aws_secret_key     = "test"
enable_eks              = true
kubernetes_version      = "1.31"
enable_api_gateway          = true
api_gateway_backend_url     = "http://host.docker.internal:3000"
api_gateway_domain_name     = "api.localhost.floci.io"
api_gateway_certificate_arn = "arn:aws:acm:eu-central-1:000000000000:certificate/local"
```

`test` / `test` to publiczna para Floci do wywołań API (S3, IAM, EKS). Nie nadaje się do `kubectl`. Webhook klastra odrzuca ją, bo dostałaby uprawnienie `cluster-admin`.

## Apply

Z katalogu `infra`, albo taskiem VS Code **Deploy infrastructure local mock**:

```bash
cd infra
mise exec -- tofu init
mise exec -- tofu apply -var-file=envs/local.tfvars
```

Po apply output `cluster_endpoint` pokazuje adres API, zwykle `https://localhost:6500`. Output `update_kubeconfig` to polecenie, które zapisuje ten adres w kubeconfigu.

## Prawdziwe AWS (`dev`)

Stan w `infra/terraform.tfstate` należy do Floci. `dev` musi mieć własny, dlatego każde polecenie dostaje `-state`. Bez tej flagi OpenTofu porówna `dev` z zasobami Floci i zechce je usunąć albo zastąpić.

```hcl
environment       = "dev"
project           = "platforma"
aws_region        = "eu-central-1"
bucket_name       = "<wolna nazwa>"
enable_recordings = true
```

`bucket_name` jest tu potrzebne, bo domyślne `platforma-dev` jest już zajęte w AWS przez kogoś innego.

```bash
cd infra
export AWS_PROFILE=buddystream
mise exec -- aws sts get-caller-identity
mise exec -- tofu plan -state=terraform.dev.tfstate -var-file=envs/dev.tfvars
mise exec -- tofu apply -state=terraform.dev.tfstate -var-file=envs/dev.tfvars
```

`enable_recordings = true` tworzy nagrywanie transmisji:

| Zasób                      | Po co                                                                                        |
| -------------------------- | -------------------------------------------------------------------------------------------- |
| Prywatny bucket S3         | Tu IVS zapisuje nagrania. S3 kasuje je po `recordings_retention_days` dniach (domyślnie 30). |
| Konfiguracja nagrywania    | Jej ARN podaje się przy tworzeniu kanału IVS. Przerwa do 30 s nie dzieli nagrania.           |
| CloudFront z dostępem OAC  | Jedyna publiczna droga do plików. Adres jest w outputcie `recordings_url`.                   |
| Polityka IAM               | Pozwala backendowi czytać nagrania z bucketa.                                                |

Backend dostaje wartości z outputów:

| Zmienna backendu                  | Output                         |
| --------------------------------- | ------------------------------ |
| `IVS_RECORDING_CONFIGURATION_ARN` | `recordings_configuration_arn` |
| `RECORDINGS_BUCKET`               | `recordings_bucket_name`       |
| `RECORDINGS_URL`                  | `recordings_url`               |

Tożsamość, z którą działa backend, musi mieć podpiętą politykę z `recordings_read_policy_arn`. Obejmuje ona tylko nagrania, uprawnienia do IVS trzeba nadać osobno. Profil `buddystream` ma pełny dostęp i jej nie potrzebuje.

IVS nie pozwala zmienić konfiguracji nagrywania. Zmiana jej ustawień tworzy nową, a istniejące kanały trzeba przepiąć na nowy ARN. Floci nie ma IVS, więc na `local` flaga zostaje wyłączona.

### CloudFront i WAF

`enable_edge = true` stawia przed aplikacją CloudFront z WAF. Wymaga bramy i serwera dostępnego pod nazwą domenową:

```hcl
enable_api_gateway      = true
enable_edge             = true
api_gateway_backend_url = "https://<domena serwera>"
```

Cała aplikacja ma wtedy jeden adres (output `url`), więc ciasteczka działają bez CORS:

| Ścieżka                                                     | Dokąd                                                                        |
| ----------------------------------------------------------- | ---------------------------------------------------------------------------- |
| `/socket.io/*`, `/api/v1/*events`, `/api/v1/statistics/live` | Wprost do serwera. Brama nie przepuszcza WebSocketów, a SSE zbiera w całości. |
| `/api/v1/users/me/alerts/*/sound`                           | Wprost do serwera. Dźwięk może mieć 12 MB, a brama przyjmuje 10 MB.          |
| `/api/*`                                                    | Przez API Gateway.                                                           |
| `/assets/*`                                                 | Zdjęcia i dźwięki z prywatnego bucketa.                                      |
| reszta                                                      | Frontend.                                                                    |

WAF liczy żądania z jednego adresu IP w ciągu 5 minut: 10 do zakładania kont, 2000 do całego API. Po przekroczeniu odpowiada 429. Liczy z opóźnieniem, więc szybka seria przechodzi, zanim limit zadziała.

CloudFront dokłada do żądań nagłówek `X-Origin-Verify` (output `origin_secret`), a brama go przekazuje. Serwer musi odrzucać żądania bez niego, inaczej da się ominąć WAF. W Traefiku wystarczy reguła trasy:

```yaml
match: "Header(`X-Origin-Verify`, `<origin_secret>`) && (PathPrefix(`/api/`) || PathPrefix(`/socket.io/`))"
```

Aplikacja dostaje adres z outputu `url`:

| Zmienna                                 | Wartość        |
| --------------------------------------- | -------------- |
| `CLIENT_ORIGIN` (backend)               | `<url>`        |
| `ASSETS_URL` (backend)                  | `<url>/assets` |
| `NUXT_PUBLIC_API_BASE` (frontend)       | `<url>/api/v1` |
| `NUXT_PUBLIC_ASSETS_BASE` (frontend)    | `<url>/assets` |

### Domena

DNS domeny jest w Cloudflare. Certyfikat dla CloudFront ma własny stan w `infra/domain`, żeby `tofu destroy` aplikacji go nie usunęło. Raz:

```bash
cd infra/domain
export AWS_PROFILE=buddystream
mise exec -- tofu init
mise exec -- tofu apply
```

Rekordy w Cloudflare, wszystkie w trybie **DNS only** (szara chmurka), bo przed aplikacją stoi już CloudFront:

| Typ   | Nazwa                                | Wartość                                | Kiedy                                 |
| ----- | ------------------------------------ | -------------------------------------- | ------------------------------------- |
| CNAME | `name` z outputu `validation_record` | `value` z outputu `validation_record`  | raz, musi zostać na stałe             |
| A     | `origin`                             | adres IP serwera                       | po każdym postawieniu serwera         |
| CNAME | `@`                                  | output `cloudfront_domain`             | po każdym utworzeniu CloudFront       |

W pliku środowiska:

```hcl
domain_name             = "buddystream.pl"
api_gateway_backend_url = "https://origin.buddystream.pl"
```

`buddystream.pl` prowadzi wtedy do CloudFront, a `origin.buddystream.pl` do serwera. Serwer potrzebuje własnego certyfikatu. W k3s pobiera go Traefik z Let's Encrypt, przez port 80:

```yaml
apiVersion: helm.cattle.io/v1
kind: HelmChartConfig
metadata:
  name: traefik
  namespace: kube-system
spec:
  valuesContent: |-
    persistence:
      enabled: true
    additionalArguments:
      - --certificatesresolvers.letsencrypt.acme.storage=/data/acme.json
      - --certificatesresolvers.letsencrypt.acme.httpchallenge.entrypoint=web
```

Trasa dostaje `entryPoints: [websecure]` i certyfikat:

```yaml
tls:
  certResolver: letsencrypt
  domains:
    - main: origin.buddystream.pl
```

## kubectl

Najpierw użytkownik IAM we Floci. Klucze `test` / `test` służą tylko do tego wywołania:

```bash
export AWS_ACCESS_KEY_ID=test
export AWS_SECRET_ACCESS_KEY=test
export AWS_DEFAULT_REGION=eu-central-1
export AWS_ENDPOINT_URL=http://localhost:4566

mise exec -- aws iam create-user --user-name kubectl
mise exec -- aws iam create-access-key --user-name kubectl
```

`AccessKeyId` i `SecretAccessKey` z odpowiedzi podmieniają zmienne. `AWS_ENDPOINT_URL` zostaje, bo `kubectl` odpala `aws eks get-token`, a ten proces musi trafić do Floci, nie do prawdziwego AWS.

```bash
export AWS_ACCESS_KEY_ID="<AccessKeyId>"
export AWS_SECRET_ACCESS_KEY="<SecretAccessKey>"

mise exec -- aws eks update-kubeconfig --name platforma-local --region eu-central-1
kubectl get nodes
```

## Argo CD

Instalacja jest ręczna. OpenTofu jej nie śledzi.

```bash
kubectl create namespace argocd
kubectl apply --server-side -n argocd -f https://raw.githubusercontent.com/argoproj/argo-cd/stable/manifests/install.yaml
```

Bez `--server-side` definicja `ApplicationSet` nie mieści się w adnotacji `last-applied-configuration` i się nie instaluje, a `argocd-applicationset-controller` restartuje się w kółko.

Potem aplikacja główna, która wgrywa resztę klastra:

```bash
kubectl apply -f cluster/argocd/root.yaml
```

Panel na localhost:

```bash
kubectl port-forward -n argocd svc/argocd-server 8080:80
```

UI: [http://localhost:8080](http://localhost:8080). Login to `admin`. Hasło:

```bash
mkdir -p tmp/
kubectl get secret -n argocd argocd-initial-admin-secret -o jsonpath="{.data.password}" | base64 -d | tee tmp/argocd.txt
```

Manifesty aplikacji trzymaj w gicie (katalog `cluster/`). Argo CD synchronizuje je do klastra. Zmiana obrazu to commit, nie `tofu apply`.

## Vault

Vault trzyma dane na wolumenie i po restarcie poda odblokowuje się sam kluczem KMS. Klucz tworzy OpenTofu w katalogu `infra`, lokalnie w Floci. Skasowanie klucza albo danych Floci (`infra-local-emulator/data`) oznacza utratę wszystkich sekretów.

Operator (Vault Secrets Operator) robi z sekretów Vault zwykłe Secrety Kubernetesa:

| Sekret w Vault                  | Kto czyta                                     | Secret             |
| ------------------------------- | --------------------------------------------- | ------------------ |
| `secret/backend`                | `backend-sa` w namespace `main`               | `backend-secrets`  |
| `database/static-creds/backend` | `backend-sa` w namespace `main`               | `backend-database` |
| `secret/grafana`                | `monitoring-grafana` w namespace `monitoring` | `grafana-admin`    |

### 1. Pierwsze uruchomienie

Raz na nowy klaster. Do inicjalizacji pod `vault-0` nie jest gotowy, a Grafana i backend czekają na sekrety.

```bash
mkdir -p tmp/
kubectl exec -n vault vault-0 -- vault operator init -format=json > tmp/vault-init.json
```

Plik zawiera token roota i klucze odzyskiwania. Nie da się ich pobrać drugi raz, więc zachowaj kopię poza repozytorium.

Zostaw w osobnym terminalu:

```bash
kubectl port-forward -n vault svc/vault 8200:8200
```

W drugim terminalu, do końca kroku 4:

```bash
export VAULT_ADDR=http://localhost:8200
export VAULT_TOKEN="$(yq -r .root_token < tmp/vault-init.json)"
export TF_VAR_vault_database_password="$(openssl rand -hex 24)"
```

### 2. Konta w bazie

Backend łączy się kontem `backend`, którego hasło zmienia Vault. Konto działa jako `app`, więc tabele mają jednego właściciela. Z istniejących kont `vault` może zmieniać tylko `backend`.

```bash
kubectl exec -i -n database "$(kubectl get pod -n database -l cnpg.io/instanceRole=primary -o name)" -c postgres -- \
  psql -d app -v ON_ERROR_STOP=1 <<SQL
CREATE ROLE backend LOGIN IN ROLE app;
ALTER ROLE backend SET role TO app;
CREATE ROLE vault LOGIN CREATEROLE PASSWORD '$TF_VAR_vault_database_password';
GRANT backend TO vault WITH ADMIN TRUE, INHERIT FALSE, SET FALSE;
SQL
```

### 3. Konfiguracja Vault

Metodę logowania, polityki, role, hasło Grafany i zmianę hasła bazy opisuje OpenTofu w `infra/vault`:

```bash
cd infra/vault
mise exec -- tofu init
mise exec -- tofu apply
cd -
```

Potem Vault zmienia też własne hasło do bazy, więc nikt inny go nie zna:

```bash
kubectl exec -n vault vault-0 -- env VAULT_TOKEN="$VAULT_TOKEN" vault write -f database/rotate-root/postgres
```

Ta konfiguracja ma własny stan. Kolejny sekret dla usługi to nowy wpis w `readers`. Po postawieniu klastra od nowa skasuj stary `infra/vault/terraform.tfstate`, bo opisuje Vault, którego już nie ma.

### 4. Sekret backendu

Wartości nie commituj.

```bash
kubectl exec -n vault vault-0 -- env \
  VAULT_TOKEN="$VAULT_TOKEN" \
  vault kv put secret/backend \
  ACCESS_TOKEN_SECRET='min-15-znakow' \
  CLIENT_ORIGIN='http://localhost:3001' \
  S3_ACCESS_KEY_ID='test' \
  S3_BUCKET='platforma-local' \
  S3_ENDPOINT='http://host.docker.internal:4566' \
  S3_REGION='eu-central-1' \
  S3_SECRET_ACCESS_KEY='test' \
  VALKEY_URL='redis://valkey.valkey.svc.cluster.local:6379'
```

Opcjonalne są tylko `VALKEY_URL` i `S3_ENDPOINT`. Bez którejkolwiek innej zmiennej pod wpada w `CrashLoopBackOff`. `CLIENT_ORIGIN` to adres frontendu, z którego backend przyjmuje żądania. Bez `VALKEY_URL` repliki działają, ale nie widzą się nawzajem. Po zapisie operator odświeża Secret w ciągu `refreshAfter` (30 s) i restartuje Deployment.

### Zmiana hasła bazy

Hasło konta `backend` zmienia się co tydzień, w poniedziałek o 3:00 UTC (`database_rotation_schedule` w `infra/vault/variables.tf`). Operator zapisuje wtedy nowy `DATABASE_URL` i restartuje backend. Otwarte połączenia działają dalej, a w próbie ze zmianą co minutę nie przepadło żadne żądanie.

Do prób można ją przyspieszyć:

```bash
mise exec -- tofu apply -var 'database_rotation_schedule=*/2 * * * *'
```

Natychmiastowa zmiana, na przykład po wycieku. Operator czeka na termin z harmonogramu, więc trzeba go obudzić adnotacją:

```bash
kubectl exec -n vault vault-0 -- env VAULT_TOKEN="$VAULT_TOKEN" vault write -f database/rotate-role/backend
kubectl annotate vaultdynamicsecret -n main backend-database rotated="$(date +%s)" --overwrite
```

## Kolejność synchronizacji backendu

Argo CD stosuje `cluster/apps/backend` falami (`argocd.argoproj.io/sync-wave`). Następna fala rusza dopiero po udanej poprzedniej.

| Fala | Co                                                                |
| ---- | ----------------------------------------------------------------- |
| `-1` | Konto usługi, logowanie do Vault, sekrety, ConfigMapa             |
| `0`  | Job `atlas-migrate`: migracje bazy                                |
| `1`  | Job `database-seed`: dane początkowe, na razie role i uprawnienia |
| `2`  | Deployment backendu i workera zdjęć                               |

Seed można uruchamiać wiele razy: dopisuje tylko brakujące role i uprawnienia, bez których nie działa rejestracja. Dane przykładowe dodaje dopiero z `SEED_SAMPLE_PASSWORD`, wspólnym hasłem tych kont. Ustawiaj je tylko lokalnie, w sekrecie `secret/backend` w Vault.

## Worker zdjęć

`media-worker` robi rozmiary wgranych zdjęć. Backend wysyła mu zadania przez SQS, a on odpowiada drugą kolejką. Obie tworzy moduł `infra/modules/image-queues`. Ich adresy są w `cluster/apps/backend/config/image-queues.yaml` i muszą zgadzać się z wyjściami `image_jobs_queue_url` i `image_results_queue_url`, z hostem widocznym z podów.

Wiadomość, która nie udała się pięć razy, trafia do kolejki z końcówką `-failed` i czeka tam 14 dni. Klucz z sekretu backendu potrzebuje na prawdziwym AWS polityki `image_queues_policy_arn`.

## Frontend

Argo CD bierze frontend z `cluster/apps/frontend`: dwie repliki i usługa `frontend-service` na porcie 3001. Nie ma sekretów, więc nie korzysta z Vault. Adresy są w `env` Deploymentu:

| Zmienna                   | Kto jej używa                 | Wartość lokalnie                        |
| ------------------------- | ----------------------------- | --------------------------------------- |
| `NUXT_API_BASE`           | serwer Nuxt, wewnątrz klastra | `http://backend-service:3000/api/v1`    |
| `NUXT_PUBLIC_API_BASE`    | przeglądarka                  | `http://localhost:3000/api/v1`          |
| `NUXT_PUBLIC_ASSETS_BASE` | przeglądarka, obrazy z S3     | `http://localhost:4566/platforma-local` |

Przeglądarka łączy się z backendem bezpośrednio, więc lokalnie trzeba wystawić obie usługi, każdą w osobnym terminalu:

```bash
kubectl port-forward -n main svc/frontend-service 3001:3001
kubectl port-forward -n main svc/backend-service 3000:3000
```

Strona jest wtedy na [http://localhost:3001](http://localhost:3001). Ten sam adres musi być w `CLIENT_ORIGIN` w sekrecie backendu.

## Valkey

Jedna replika Valkey 8.1 stoi w namespace `valkey`. Argo CD bierze ją z `cluster/platform/valkey`. Usługa jest tylko wewnątrz klastra, na porcie 6379, bez hasła. Dyskiem jest wolumen 1 Gi (`appendonly`). Adres dla backendu:

```text
redis://valkey.valkey.svc.cluster.local:6379
```

## Monitoring

Argo CD bierze z `cluster/platform/monitoring` zestaw LGTM bez części, które tu nic nie wnoszą:

| Część      | Stan                                                                  |
| ---------- | --------------------------------------------------------------------- |
| Prometheus | Metryki backendu, PostgreSQL, podów i węzła. Trzyma 30 dni.           |
| Loki       | Logi wszystkich podów, zbiera je Alloy. Trzyma 7 dni.                 |
| Grafana    | Panele z gita, zmiany zrobione w przeglądarce się nie zapisują.       |
| Mimir      | Brak. To Prometheus na wiele instancji, a tu wystarcza jedna.         |
| Tempo      | Brak. Backend nie wysyła śladów (trace).                              |

Wyłączone są też Alertmanager i alerty, bo nikt ich nie odbiera.

```bash
kubectl port-forward -n monitoring svc/monitoring-grafana 3002:80
```

Grafana jest wtedy na [http://localhost:3002](http://localhost:3002). Login to `admin`, a hasło losuje i przechowuje Vault:

```bash
kubectl get secret -n monitoring grafana-admin -o jsonpath='{.data.admin-password}' | base64 -d
```

Nowe hasło: zwiększ `grafana_password_version` w `infra/vault/variables.tf` i zrób tam `tofu apply`. Operator zrestartuje Grafanę w ciągu około minuty.

Panel platformy to **BuddyStream**. Logi są też w zakładce Explore, źródło Loki, na przykład `{namespace="main", container="backend"} |= "failed"`.

Żeby zmienić panel, wyeksportuj go z Grafany jako JSON i podmień plik w `cluster/platform/monitoring/dashboards`. Nowy plik trzeba dopisać w `kustomization.yaml`.

Backend podaje metryki na porcie 9464, który włącza `METRICS_PORT`.

## Destroy

Task **destroy infrastructure** kasuje bucket i klaster. Sam klaster, bez bucketa:

```bash
cd infra
mise exec -- tofu destroy -target=module.eks -var-file=envs/local.tfvars
```

`DeleteCluster` zatrzymuje kontener k3s. Argo CD i zsynchronizowane aplikacje giną razem z nim. Przy następnym apply klaster jest pusty i Argo CD trzeba zainstalować od nowa.
