#!/usr/bin/env bash
# 토폴로지(Orchestrator), 각 노드의 역할, ProxySQL 호스트그룹을 한 번에 보여준다.
set -uo pipefail
NS=mysql
secret() { kubectl -n "$NS" get secret mysql-credentials -o "jsonpath={.data.$1}" | base64 -d; }

echo "== pods"
kubectl -n "$NS" get pods -o wide

echo; echo "== MySQL 노드"
ROOT=$(secret MYSQL_ROOT_PASSWORD)
for p in $(kubectl -n "$NS" get pods -l app=mysql -o name); do
  kubectl -n "$NS" exec "$p" -c mysql -- env MYSQL_PWD="$ROOT" mysql -h127.0.0.1 -uroot -NBe \
    "SELECT @@report_host, IF(@@read_only,'read-only','WRITABLE'),
            IFNULL((SELECT CONCAT('source=', HOST) FROM performance_schema.replication_connection_configuration LIMIT 1),'(no source)'),
            IFNULL((SELECT CONCAT('io=', SERVICE_STATE) FROM performance_schema.replication_connection_status LIMIT 1),'')" \
    2>/dev/null || echo "$p: 접속 불가"
done

echo; echo "== Orchestrator 토폴로지"
kubectl -n "$NS" exec orchestrator-0 -c discover -- \
  curl -fsS -m 5 http://127.0.0.1:3000/api/topology/mysql 2>/dev/null || echo "(아직 discover 되지 않음)"

echo; echo "== ProxySQL runtime_mysql_servers (10=writer, 20=reader)"
ADMIN=$(secret PROXYSQL_ADMIN_PASSWORD)
pod=$(kubectl -n "$NS" get pods -l app=proxysql -o name | head -1)
kubectl -n "$NS" exec "$pod" -- mysql -h127.0.0.1 -P6032 -uadmin -p"$ADMIN" -te \
  "SELECT hostgroup_id, hostname, status FROM runtime_mysql_servers ORDER BY 1,2" 2>/dev/null
