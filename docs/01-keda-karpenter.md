# Autoscaling no lab: KEDA (pods) e Karpenter simulado com KWOK (nós)

Pré-requisito: cluster kind do [guia do zero](00-do-zero.md) rodando (`kubectl get nodes` mostra `lab-control-plane`, `lab-worker` e `lab-worker2`). Todos os comandos abaixo rodam **dentro de `srv-k8s-iad-01`** (`ssh -J opc@<IP_DO_BASTION> opc@10.10.2.11`), onde já estão `kubectl`, `helm`, `docker` e `kind`.

| Ferramenta | Escala | Neste lab |
| :--- | :--- | :--- |
| **KEDA** | **pods** (réplicas de um Deployment) a partir de eventos: cron, filas, métricas, HTTP… | funciona igual a um cluster real |
| **Karpenter** | **nós** (cria e remove máquinas conforme pods pendentes) | **simulado**: o provider KWOK cria nós falsos, sem VM e sem custo |

Por que simulado: o Karpenter real chama a API da nuvem para criar VMs (providers oficiais: AWS e Azure). Na OCI Always Free isso não existe, e cada VM a mais seria cobrada. O [KWOK](https://kwok.sigs.k8s.io/) cria nós que o Kubernetes enxerga como reais, mas que não rodam containers: dá para ver todo o ciclo do Karpenter (pending → provisiona → consolida → remove) com custo zero.

---

## Parte 1: KEDA

### 1.1 Instalar

```bash
helm repo add kedacore https://kedacore.github.io/charts
helm repo update
helm install keda kedacore/keda --namespace keda --create-namespace
kubectl -n keda get pods   # aguarde todos Running
```

Fonte: [keda.sh/docs/latest/deploy](https://keda.sh/docs/latest/deploy/).

### 1.2 Aplicação de exemplo nos workers (node group `apps`)

```bash
cat <<'EOF' | kubectl apply -f -
apiVersion: apps/v1
kind: Deployment
metadata:
  name: hello
spec:
  replicas: 0
  selector:
    matchLabels: { app: hello }
  template:
    metadata:
      labels: { app: hello }
    spec:
      nodeSelector:
        node-group: apps          # só nos workers do kind
      containers:
        - name: nginx
          image: nginx:alpine
          resources:
            requests: { cpu: 100m, memory: 64Mi }
EOF
```

### 1.3 Escalar por horário (cron scaler, sem dependência externa)

Sobe para 6 réplicas nos minutos 0-4 de cada intervalo de 10 minutos e volta a **zero** no resto do tempo:

```bash
cat <<'EOF' | kubectl apply -f -
apiVersion: keda.sh/v1alpha1
kind: ScaledObject
metadata:
  name: hello-cron
spec:
  scaleTargetRef:
    name: hello
  minReplicaCount: 0
  maxReplicaCount: 10
  triggers:
    - type: cron
      metadata:
        timezone: America/Sao_Paulo
        start: "*/10 * * * *"
        end: "5-59/10 * * * *"
        desiredReplicas: "6"
EOF

kubectl get scaledobject hello-cron
kubectl get hpa                   # o KEDA cria e gerencia um HPA
kubectl get pods -o wide -w       # veja as réplicas subirem e descerem nos workers
```

Depois troque o trigger por um de fila (RabbitMQ, Kafka, Redis…) ou de métrica (Prometheus) para ver o mesmo comportamento por evento. Lista de scalers: [keda.sh/docs/latest/scalers](https://keda.sh/docs/latest/scalers/).

---

## Parte 2: Karpenter com o provider KWOK (nós simulados)

> ⚠️ O provider KWOK é a ferramenta de **desenvolvimento e teste** do projeto Karpenter. Segundo o [README oficial](https://github.com/kubernetes-sigs/karpenter/blob/main/kwok/README.md): é **compilado a partir do código-fonte** (não há Helm chart pronto), exige um registry de imagens (no kind: `KWOK_REPO=kind.local`, que carrega a imagem direto nos nós) e **não deve haver outro Karpenter instalado** no cluster. O README não fala de ARM64; na VM ARM a compilação é nativa, mas não foi testada neste lab. Se algo abaixo divergir do README, vale o README.

### 2.1 Ferramentas de build

```bash
sudo dnf install -y git make jq
# Go: use a versão pedida no go.mod do repositório do Karpenter (arm64)
GO_VERSION=$(curl -s https://go.dev/VERSION?m=text | head -1)
curl -fsSL "https://go.dev/dl/${GO_VERSION}.linux-arm64.tar.gz" | sudo tar -C /usr/local -xz
echo 'export PATH=$PATH:/usr/local/go/bin:$HOME/go/bin' >> ~/.bashrc && source ~/.bashrc
go version
```

### 2.2 Compilar e instalar

```bash
git clone https://github.com/kubernetes-sigs/karpenter.git
cd karpenter
export KWOK_REPO=kind.local          # imagem vai direto para os nós do kind
export KIND_CLUSTER_NAME=lab         # nome do cluster deste lab
make install-kwok                    # instala o KWOK no cluster
make apply                           # compila e instala o Karpenter (provider KWOK)
kubectl get pods -A | grep -i karpenter
```

Na VM de 2 OCPUs a primeira compilação demora alguns minutos. Para remover: `make delete` e `make uninstall-kwok`.

### 2.3 NodePool e teste

1. Crie um `NodePool` usando o exemplo do [README do KWOK](https://github.com/kubernetes-sigs/karpenter/blob/main/kwok/README.md). O exemplo filtra `kubernetes.io/arch` por `amd64`: como os nós são falsos, a arquitetura é só um rótulo e não precisa bater com a VM ARM.
2. Crie um Deployment com mais pods do que os workers do kind comportam (por exemplo `requests.cpu: 1` e 10 réplicas), direcionado aos nós do Karpenter (veja no README o `nodeSelector`/`tolerations` dos nós KWOK).
3. Acompanhe:

```bash
kubectl get pods -o wide -w          # pods Pending → Running nos nós novos
kubectl get nodeclaims,nodes -w      # Karpenter criando nós "kwok"
kubectl logs -n kube-system -l app.kubernetes.io/name=karpenter -f   # namespace pode variar; veja o kubectl get pods -A
```

4. Reduza as réplicas para 0 e veja a **consolidação**: o Karpenter remove os nós vazios.

### 2.4 KEDA + Karpenter juntos

Aponte o `ScaledObject` da Parte 1 para o Deployment do passo 2.3:

1. KEDA aumenta as réplicas (cron ou fila).
2. Os pods não cabem nos workers e ficam `Pending`.
3. Karpenter cria nós KWOK para eles.
4. KEDA reduz as réplicas; Karpenter consolida e remove os nós.

É o mesmo fluxo de um EKS com KEDA + Karpenter; a diferença é que aqui os nós novos são simulados.

---

## Limpeza

```bash
kubectl delete scaledobject hello-cron; kubectl delete deployment hello
helm uninstall keda -n keda
cd ~/karpenter && make delete && make uninstall-kwok
```

Para zerar tudo: destrua e crie de novo a `iac/main-stack` pela pipeline (a VM e o cluster são recriados; a rede continua).
