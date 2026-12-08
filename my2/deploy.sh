#!/usr/bin/env bash
# 현재 kubectl 컨텍스트에 MySQL(StatefulSet) + Orchestrator + ProxySQL 을 배포한다.
# 사용법: KUBECONFIG=$HOME/.kube/kubeadm.conf ./deploy.sh
set -euo pipefail
cd "$(dirname "$0")"
NS=mysql

kubectl apply -f manifests/00-namespace.yaml

# 비밀번호는 최초 1회만 랜덤 생성한다 (sed 치환/SQL 에 안전하도록 영숫자만).
if ! kubectl -n "$NS" get secret mysql-credentials >/dev/null 2>&1; then
  gen() { head -c 64 /dev/urandom | base64 | tr -dc 'A-Za-z0-9' | head -c 24; }
  kubectl -n "$NS" create secret generic mysql-credentials \
    --from-literal=MYSQL_ROOT_PASSWORD="$(gen)" \
    --from-literal=REPL_PASSWORD="$(gen)" \
    --from-literal=ORC_TOPOLOGY_PASSWORD="$(gen)" \
    --from-literal=MONITOR_PASSWORD="$(gen)" \
    --from-literal=APP_PASSWORD="$(gen)" \
    --from-literal=PROXYSQL_ADMIN_PASSWORD="$(gen)"
fi

kubectl apply -f manifests/

kubectl -n "$NS" rollout status statefulset/mysql --timeout=10m
kubectl -n "$NS" rollout status statefulset/orchestrator --timeout=5m
kubectl -n "$NS" rollout status deployment/proxysql --timeout=5m

echo
echo "배포 완료. 상태 확인: ./status.sh"
