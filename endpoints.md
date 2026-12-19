# Local Compose endpoints

Use `localhost` from the host machine. From another container on a shared Compose
network, use the service name and the container port. HTTP health URLs below match
the checks in `docker-compose.yml`.

## Application services

| Service | Host endpoint | Container endpoint | Health endpoint |
| --- | --- | --- | --- |
| `dfs-config-server` | `http://localhost:9081/{application}/{profile}` | `http://dfs-config-server:9081/{application}/{profile}`* | `http://localhost:9081/dfs-user-management/dev` |
| `dfs-authorization-server` | `http://localhost:8082/dfs-authorization-server/` | `http://dfs-authorization-server:8082/dfs-authorization-server/` | `http://localhost:8082/dfs-authorization-server/actuator/health` |
| `dfs-otp-management` | `http://localhost:8084/dfs-otp-management/` | `http://dfs-otp-management:8084/dfs-otp-management/` | `http://localhost:8084/dfs-otp-management/actuator/health` |
| `dfs-kyc-management` | `http://localhost:8089/dfs-kyc-management/` | `http://dfs-kyc-management:8089/dfs-kyc-management/` | `http://localhost:8089/dfs-kyc-management/actuator/health` |
| `dfs-user-management` | `http://localhost:8086/dfs-user-management/` | `http://dfs-user-management:8086/dfs-user-management/` | `http://localhost:8086/dfs-user-management/actuator/health` |
| `dfs-login-management` | `http://localhost:8085/dfs-login-management/` | `http://dfs-login-management:8085/dfs-login-management/` | `http://localhost:8085/dfs-login-management/actuator/health` |
| `dfs-service-management` | `http://localhost:8088/dfs-service-management/` | `http://dfs-service-management:8088/dfs-service-management/` | `http://localhost:8088/dfs-service-management/actuator/health` |
| `dfs-wallet-management` | `http://localhost:8087/dfs-wallet-management/` | `http://dfs-wallet-management:8087/dfs-wallet-management/` | `http://localhost:8087/dfs-wallet-management/actuator/health` |
| `dfs-core` | `http://localhost:8800/dfs-core/` | `http://dfs-core:8800/dfs-core/` | `http://localhost:8800/dfs-core/swagger-ui.html` |

`dfs-config-server` is enabled only with the `remote-config` profile. Its config
fetch pattern is `/{application}/{profile}`; the listed health check fetches the
`dfs-user-management` `dev` configuration. It currently has no shared network
with the other services, so the container endpoint marked `*` is not reachable
from them without a network change.

## Infrastructure and local integrations

| Service | Host endpoint | Container endpoint / notes |
| --- | --- | --- |
| `postgres` | `localhost:5434` (PostgreSQL) | `postgres:5432`; database `swapdevdb` |
| `redis` | `localhost:6380` (Redis) | `redis:6379` |
| `mailpit` | `http://localhost:8025/` (web UI) | `mailpit:8025` (web UI), `mailpit:1025` (SMTP; not published to host) |
| `sink` | No host port published | `http://sink:8080`; local catch-all mock used for SMS, ANQA, and CMS requests (for example `/sms`, `/anqa`, `/cms/`) |
| `farex` | `http://localhost:8090/` | `http://farex:8080/`; mock endpoints: `/health`, `/face/add`, `/face/verify`, `/face/delete` |

`sink` and `farex` are local mocks, not production integrations. The Compose
healthcheck for `sink` only checks that its port accepts a connection; Farex
health is `http://localhost:8090/health` from the host.