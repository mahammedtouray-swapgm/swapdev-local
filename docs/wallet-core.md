# Afropay Wallet Core

This document covers only `afropay-wallet-core`, specifically the runnable `core` application (`dfs-core`). Supporting services are in `afropay-wallet-micro`.

## Repository contents

- `core` — runnable wallet-core Spring Boot application.
- `resource-server` — shared OAuth/resource-server security module.
- `dfs-common-config` — configuration copy.
- `dfs-common-request-response` — shared module copy.
- `Dockerfile.local` — local Docker build.

The local Docker build intentionally copies the common request/response module from wallet-micro because the copy in this repository is documented as stale.

## Application

The application listens on port 8800. The local edge proxy exposes it as `/dfs-core`.

## Direct service calls

| Dependency | Configured target | Function |
|---|---|---|
| Authorization Server | `dfs-authorization-server:8082/dfs-authorization-server` | OAuth token issuance and checking |
| User Management | `dfs-user-management:8086/dfs-user-management` | User/entity lookup, registration, master data, status/device/email operations |
| Login Management | `dfs-login-management:8085/dfs-login-management` | MPIN, password, security-question, social-login, client validation |
| Wallet Management | `dfs-wallet-management:8087/dfs-wallet-management` | Wallet lookup, system wallets, history, key/value and unregistered-wallet operations |
| Balance Transfer | `dfs-balance-transfer:9096/dfs-balance-transfer` | Transfers, reversals, transaction metadata |
| OTP Management | `dfs-otp-management:8084/dfs-otp-management` | OTP generation and validation |
| Service Management | `dfs-service-management:8088/dfs-service-management` | Service and utility-charge information |
| Limit Capping | `dfs-limit-capping:9097` | Limit/capping operations when enabled |
| Loyalty Management | `dfs-loyalty-management:8083/dfs-loyalty-management` | Loyalty conversion operations |
| Spice Biller Gateway | `dfs-spice-biller-gateway:9092/dfs-spice-biller-gateway` | Meter, GAMSWITCH, and NAWEC operations |
/| New Remittance | `dfs-remittance-service:9034/dfs-remittance-service` | Remittance transfer endpoints |
| Legacy Remittance | `dfs-remmitance-mgmt:9033` | Coupon-management endpoints |
| MasterPass | `dfs-masterpass-management:9098/dfs-masterpass-management` | Card and card-payment operations |
| Airtime Top-up | Core properties use port 9000 | Airtime APIs; the microservice source declares 9090, so this is a mismatch |
| CMS | `wallet-cms:8090` | Settings, offers, notifications, and content |

Core also calls external SMTP ticketing, Food Comet, SMS, S3, payment, and provider APIs for feature-specific flows.

## Main flows

Registration/authentication: `client -> dfs-core -> User Management -> Login Management -> Authorization Server -> Wallet Management`.

Balance operation: `client -> dfs-core -> Authorization Server -> User Management -> Wallet Management -> Balance Transfer`.

Biller operation: `client -> dfs-core -> Biller Gateway or Spice Biller Gateway -> configured biller provider`.

Airtime operation: `client -> dfs-core -> Airtime Top-up -> Reloadly`.

## Prerequisites

- A sibling checkout of `afropay-wallet-micro`, because `Dockerfile.local` consumes its common request/response module.
- Docker Desktop and Compose, or a compatible JDK/Maven environment.
- PostgreSQL-backed supporting services: User, Login, Wallet, Balance Transfer, and feature-specific services.
- Redis. Local Docker uses host `redis`, port 6379, password `localdev`, TLS disabled; default core properties point to TLS-enabled AWS ElastiCache and must be overridden.
- Authorization Server credentials and matching OAuth endpoints.
- CMS, SMS, email, biller, airtime, payment, and provider credentials, or local mocks.

## Supported local startup

Use the root-level `local-dev/docker-compose.yml`. It builds wallet-core from the sibling checkout and starts PostgreSQL, Redis, Mailpit, a local sink, Authorization Server, User Management, wallet-core, and Nginx.

Local endpoints are wallet-core `http://localhost:8800/dfs-core`, Authorization Server `http://localhost:8082/dfs-authorization-server`, and User Management `http://localhost:8186/dfs-user-management`.

This stack disables Config Server, Eureka, Zipkin, real SMS/email, ANQA, CMS, and event publishing. It does not start Wallet Management, Balance Transfer, Login, OTP, biller, MasterPass, Loyalty, Remittance, or Airtime services. Only flows supported by the reduced stack are available.

## Core-specific findings

1. Wallet-core is not standalone; normal wallet flows require multiple wallet-micro services.
2. Core configuration names both `dfs-remittance-service` and `dfs-remmitance-mgmt`, which are different applications.
3. Core expects Airtime Top-up on port 9000, while `dfs-airtime-topup-service` declares port 9090.
4. Core uses Docker service hostnames; host-run services need URL overrides.
5. Core defaults contain environment-specific credentials and provider URLs. Rotate exposed secrets and supply them through environment variables or a secrets manager.
