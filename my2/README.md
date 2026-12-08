# MySQL on Kubernetes — StatefulSet + Orchestrator + ProxySQL

| 구성 요소 | 리소스 | 역할 |
|---|---|---|
| MySQL 8.0 ×3 | StatefulSet `mysql` | GTID 비동기 복제 (primary 1 + replica 2) |
| Orchestrator | StatefulSet `orchestrator` | 토폴로지 감시, primary 장애 시 자동 승격 |
| ProxySQL ×2 | Deployment `proxysql` | 앱 접속점. `read_only` 값으로 writer/reader 자동 분류, 읽기/쓰기 분리 |

모두 `mysql` 네임스페이스에 있다.

## 배포 / 확인

```bash
export KUBECONFIG="$HOME/.kube/kubeadm.conf"
./deploy.sh     # 최초 실행 시 비밀번호를 랜덤 생성해 Secret mysql-credentials 에 저장
./status.sh     # 노드 역할, Orchestrator 토폴로지, ProxySQL 호스트그룹
```

## 접속

- 앱: `proxysql.mysql.svc:6033`, 계정 `app`, DB `app`
  (비밀번호: `kubectl -n mysql get secret mysql-credentials -o jsonpath='{.data.APP_PASSWORD}' | base64 -d`)
- Orchestrator UI: `kubectl -n mysql port-forward svc/orchestrator 3000` → http://localhost:3000
- ProxySQL admin: 파드 안에서 `mysql -h127.0.0.1 -P6032 -uadmin -p<PROXYSQL_ADMIN_PASSWORD>`

## 동작 방식

- 모든 MySQL 노드는 항상 `super_read_only=ON` 으로 기동한다. 쓰기 가능 여부는 런타임에만 결정된다.
- 각 MySQL 파드의 `agent` 사이드카는 "소스가 없고 read-only 인" 노드만 처리한다.
  쓰기 가능한 피어가 있으면 그 밑으로 붙고, 피어들이 자신을 소스로 보고 있으면 쓰기를 다시 연다.
  이미 복제 중인 노드의 토폴로지는 건드리지 않는다 (Orchestrator 담당).
- primary 가 죽으면 Orchestrator 가 레플리카 하나를 승격(`read_only=0`)하고 나머지를 그 밑으로 옮긴다.
  ProxySQL monitor 가 `read_only` 변화를 보고 writer 호스트그룹(10)을 바꾼다.
- 죽었던 옛 primary 는 다시 뜨면 agent 가 새 primary 의 레플리카로 붙인다.

## 알아둘 점

- 비동기 복제라서 페일오버 순간 primary 에만 있던 트랜잭션은 유실될 수 있다.
  그 경우 옛 primary 가 errant GTID 를 가져 복제가 깨질 수 있으며, 데이터 디렉터리를 비우고 다시 붙여야 한다.
- 새 레플리카는 primary 의 binlog 로 처음부터 따라잡는다 (보존 7일). 그보다 오래된 클러스터에 노드를 새로 붙이려면 백업/clone 이 필요하다.
- Orchestrator 는 1대(SQLite)다. Orchestrator 가 내려가 있는 동안에는 자동 페일오버가 없다.
- 스토리지는 hostPath 정적 PV (`manifests/05-storage.yaml`, 노드의 `/var/lib/mysql-k8s/`)다. 단일 노드 클러스터용이다.
- MySQL 대수를 바꾸려면 StatefulSet `replicas` 와 `MYSQL_REPLICAS`, PV, ProxySQL `mysql_servers`, Orchestrator `MYSQL_HOSTS` 를 함께 고쳐야 한다.
- SELECT 는 레플리카로도 가므로 쓰기 직후 읽기는 복제 지연만큼 예전 값을 볼 수 있다.

## 삭제

```bash
kubectl delete ns mysql
kubectl delete -f manifests/05-storage.yaml
# 데이터까지 지우려면 노드에서: sudo rm -rf /var/lib/mysql-k8s
```
