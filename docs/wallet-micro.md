# Afropay Wallet Microservices

This document covers only `afropay-wallet-micro`. The runnable wallet-core application is in the separate `afropay-wallet-core` repository and is documented in `wallet-core.md`.

## Service inventory

| Service | Port | Primary dependencies |
|---|---:|---|
| dfs-config-server | 9081 | Git configuration repository and credentials |
| dfs-eureka-server | 9080 | Eureka registry |
| dfs-authorization-server | 8082 | PostgreSQL, Redis, optional IMS |
| dfs-user-management | 8086 | PostgreSQL, login, wallet, MasterPass, SMTP, SMS, CMS, optional ANQA/IMS |
| dfs-login-management | 8085 bootstrap / 8081 local | PostgreSQL, Eureka, user, OTP, authorization, Zipkin |
| dfs-otp-management | 8084 | PostgreSQL, SMS/notification provider |
| dfs-wallet-management | 8087 | PostgreSQL, user, service, balance-transfer, remittance, accounting, Redis/Eureka by profile |
| dfs-balance-transfer | 9096 | PostgreSQL, accounting, ANQA, AvadaPay, IMS |
| dfs-service-management | 8088 | PostgreSQL, user, wallet, balance-transfer, billers |
| dfs-kyc-management | 8086 | PostgreSQL, Farex or mock, CMS/document services |
| dfs-campaign-management | 9082 | PostgreSQL, Eureka, Config Server |
| dfs-loyalty-management | 8083 | PostgreSQL, user/service services, Eureka/Zipkin |
| dfs-limitCapping-management | 9097 | PostgreSQL, Config Server, optional Eureka |
| dfs-masterpass-management | 9098 | PostgreSQL, Redis, MasterCard/core APIs |
| dfs-merchant-quicktap-management | 7091 bootstrap | PostgreSQL, Redis/token services, Config Server |
| dfs-notification-management | 7172 | PostgreSQL, SMTP/SMS/WebSocket infrastructure |
| dfs-bulk-service | 8095 | PostgreSQL, notification endpoint, filesystem storage |
| dfs-biller-gateway | 8089 | PostgreSQL, user, wallet, balance-transfer, biller/DAO APIs |
| dfs-spice-biller-gateway | 9092 | PostgreSQL, wallet, balance-transfer, GAMSWITCH, NAWEC |
| dfs-gamswitch-service | 8081 | GAMSWITCH APIs |
| dfs-airtime-topup-service | 9090 | Reloadly OAuth and top-up APIs |
| billermock | 9095 | Standalone mock biller API |
| incentive-management-system | 8099 | PostgreSQL, wallet, user, balance-transfer, CMS |
| dfs-accounting-service | 9035 | PostgreSQL/Flyway, Xero, accounting events |
| remittance-service | 9034 | PostgreSQL/Flyway, balance-transfer, authorization, user/wallet, accounting, PixPay, ANQA, AfroExpress |
| dfs-remmitance-management | 9033 | Older remittance implementation and external integrations |

`dfs-common-request-response` and `swap-event-spring-boot-starter` are libraries, not services.

## Runtime relationships

`dfs-core` calls Authorization Server, User Management, Login Management, Wallet Management, Balance Transfer, Service Management, OTP, biller gateways, MasterPass, Loyalty, and Airtime Top-up.

Wallet Management calls User Management, Service Management, Balance Transfer, Remittance, and Accounting.

Balance Transfer calls Accounting, Incentive Management System, ANQA, and AvadaPay.

Remittance Service calls Balance Transfer, Authorization Server, Accounting, PixPay, ANQA, and AfroExpress/provider APIs.

Config Server supplies configuration to most legacy Config Clients. Eureka supplies discovery only where enabled by the active profile.

## Prerequisites

- Compatible JDK and Maven/Maven Wrapper per service.
- Docker Desktop and Compose.
- PostgreSQL with required databases, schemas, users, passwords, and migrations.
- Redis for Authorization Server and selected session/cache components.
- Git configuration repository credentials when Config Server is enabled.
- Eureka at port 9080 when discovery is enabled.
- Credentials or mocks for Xero, PixPay, ANQA, Reloadly, GAMSWITCH, NAWEC, AvadaPay, Farex, SMTP, SMS, CMS/S3, and selected providers.

Most services point to `http://dfs-config-server:9081`. Each service must either use Config Server with the correct Git-backed application/profile files or disable it and receive a complete local configuration. Inside Docker, use service names such as `postgres`, `redis`, and `dfs-eureka-server`; `localhost` and `127.0.0.1` refer to the current container.

The repository currently mixes `swapdb`/`swap`/`swaplocal`, `swapdevdb`/`client_user`, `localhost:5434`, `postgres:5432`, and AWS RDS settings. These must be standardized per environment.

## Local integration stack

The complete local Compose file is `C:/Users/medmaha/swapgm/local-dev/docker-compose.yml`, outside this repository. It starts PostgreSQL, Redis, Mailpit, a local sink, Authorization Server, User Management, wallet-core, and Nginx. It does not start every service in this repository.

It disables Config Server, Eureka, Zipkin, real SMS/email, ANQA, CMS, and event publishing. It is a minimal wallet-core development environment, not a full platform environment.

## Findings

1. There is no repository-wide Compose definition.
2. Login Management has conflicting port values, and KYC conflicts with User Management on port 8086.
3. Several services use host-loopback URLs that are invalid inside Docker.
4. Database credentials and database names are inconsistent across local configurations.
5. `dfs-remmitance-management` and `remittance-service` are separate applications.
6. Checked-in properties and terminal output have contained credentials/API keys; rotate them and use environment variables or a secrets manager.
