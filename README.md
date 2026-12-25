# EDIDS – Egg Distribution & Instant Delivery System

Backend, server setup and Android apps for the **Farm Owner → Retailer → Customer** egg business (SRS v1.1).

| Part | Technology | Folder |
|---|---|---|
| Backend API (modular monolith) | Java 21, Spring Boot 3.4, Spring JDBC, Flyway | `backend/` |
| Database | MySQL 8.4 (InnoDB, row locks, binlog) | `deploy/mysql/` |
| Reverse proxy, HTTPS, rate limits | Nginx 1.27 + Let's Encrypt (certbot) | `deploy/nginx/` |
| Monitoring (optional) | Prometheus + Grafana | `deploy/prometheus/`, `deploy/grafana/` |
| Mobile apps (Android) | Flutter: one Farm2Home app for customers, retailers, staff and owner | `apps/` (see `apps/README.md`) |

## 1. Server requirements

- Ubuntu 22.04 or 24.04, 2 vCPU, 4 GB RAM, 40 GB disk (enough for 12–50 shops).
- A domain name (for example `api.yourfarm.in`) with an **A record** pointing to the server IP.
- Ports 22, 80 and 443 open.

## 2. First-time installation (copy-paste)

```bash
# 1) as root on a fresh server
sudo apt-get update && sudo apt-get install -y git
sudo git clone <your-repo-url> /opt/edids
cd /opt/edids
sudo ./scripts/server-setup.sh          # docker, firewall, fail2ban, swap, auto-updates

# 2) secrets
sudo make secrets                       # creates .env with random passwords (prints owner password)
sudo nano .env                          # set DOMAIN, LETSENCRYPT_EMAIL, OWNER_MOBILE, SMS/FCM/Razorpay keys

# 3) Firebase service-account file (for push notifications)
sudo cp ~/fcm-service-account.json deploy/secrets/fcm.json
sudo chmod 640 deploy/secrets/fcm.json
#    and in .env:  FCM_CREDENTIALS_FILE=/run/secrets/edids/fcm.json

# 4) start
sudo make build
sudo make up
sudo make ps                            # mysql, backend, nginx should be healthy / up

# 5) real HTTPS certificate (DNS must point to this server)
sudo make ssl
sudo make health                        # {"status":"UP"}
```

The first owner account is created automatically from `OWNER_MOBILE` / `OWNER_PASSWORD`.

### Shortcut: AWS EC2 from the laptop

Start an Ubuntu 24.04 server (`t3.small` or larger, 20 GB disk, ports 22/80/443 open) with an Elastic IP and a key
pair named `farm2home`. Leave the downloaded `farm2home.pem` in the Windows Downloads folder and run:

```bash
make aws IP=1.2.3.4                     # first time; add APP_DOMAIN=yourfarm.in when you own a domain
make aws                                # every later update
```

It installs Docker, creates new passwords on the server, copies the email settings from the laptop's `.env`, starts
everything, gets the HTTPS certificate and serves the app at `https://DOMAIN/`. Without a domain it uses the free
address `1-2-3-4.sslip.io`. Laptop test data is not copied.

## 3. Daily operations

```bash
make logs                               # follow backend logs
make ps                                 # status of all containers
make backup                             # database backup into ./backups
make restore FILE=backups/edids_20261220_023000.sql.gz
make deploy                             # after git pull: backup + rebuild + restart + health check
make monitoring                         # Prometheus + Grafana at https://DOMAIN/grafana/
make shell-db                           # MySQL shell
```

Automatic daily backup (02:30) and log of results:

```bash
sudo mkdir -p /opt/edids/backups
( sudo crontab -l 2>/dev/null; echo "30 2 * * * cd /opt/edids && ./scripts/backup.sh >> backups/backup.log 2>&1" ) | sudo crontab -
```

Update to a new version:

```bash
cd /opt/edids
sudo git pull
sudo make deploy
```

## 4. Applying a patch

```bash
cd /opt/edids                       # or any empty folder for a new repo: git init && cd ...
git am < edids-backend-v1.patch     # keeps commit history
# or, without commits:
git apply --index edids-backend-v1.patch
```

## 5. Developer setup

```bash
# tools: JDK 21, Maven 3.9, Docker
make test-db                         # throwaway MySQL on port 3307
make test                            # 17 integration tests incl. 50 parallel orders on 500 eggs

# run the API locally
cd backend
export JWT_SECRET=$(openssl rand -base64 48) DB_URL='jdbc:mysql://127.0.0.1:3307/edids?useSSL=false&allowPublicKeyRetrieval=true' DB_USER=root DB_PASSWORD=test
export OWNER_MOBILE=9000000000 OWNER_PASSWORD=ChangeMe12345 API_DOCS_ENABLED=true
mvn spring-boot:run
# Swagger UI: http://localhost:8080/swagger-ui.html
```

With `SMS_PROVIDER=log` the OTP is printed in the backend log (`[DEV-SMS] OTP for ...`). Never use this in production.

## 6. Configuration (.env)

| Variable | Purpose |
|---|---|
| `DOMAIN`, `LETSENCRYPT_EMAIL` | HTTPS certificate |
| `MYSQL_ROOT_PASSWORD`, `DB_USER`, `DB_PASSWORD` | Database |
| `JWT_SECRET` | Token signing key (64 random chars) |
| `OWNER_MOBILE`, `OWNER_PASSWORD` | First owner login |
| `BREVO_API_KEY`, `EMAIL_FROM`, `EMAIL_FROM_NAME` | Email codes for registration and forgotten passwords; the sender must be verified in Brevo |
| `OWNER_EMAIL` | Lets the owner reset a forgotten password |
| `SMS_PROVIDER=msg91`, `MSG91_*` | OTP and fallback SMS (DLT-approved templates) |
| `FCM_PROJECT_ID`, `FCM_CREDENTIALS_FILE` | Push notifications |
| `ADMIN_MOBILE`, `ADMIN_EMAIL` | Admin login, made without a password on the next start: use "Forgot password" on the Admin login. The admin can do everything the owner can, plus logins, all settings, connected services and change history |
| `GOOGLE_MAPS_SERVER_KEY`, `GOOGLE_MAPS_WEB_KEY` | Google map and place search, used when both are set. Server key: Places API (New) + Geocoding API, limited to the server's IP. Web key: Maps JavaScript API, limited to the website |
| `GOOGLE_MAPS_ANDROID_KEY` | Google map in the APK, read by `make apk` on the laptop. Maps SDK for Android, limited to the package and SHA-1 that `make apk` prints |
| `MAP_TILE_URL`, `MAP_ATTRIBUTION`, `GEO_SEARCH_URL`, `GEO_USER_AGENT` | Map pictures and place search. Default: the free OpenStreetMap servers, fine for light use; use a paid provider when traffic grows. The villages of Nawada and Jehanabad come from our own list, `backend/src/main/resources/geo/villages.csv` (GeoNames, CC BY 4.0) |
| `RAZORPAY_KEY_ID`, `RAZORPAY_KEY_SECRET`, `RAZORPAY_WEBHOOK_SECRET` | Online payments |
| `API_DOCS_ENABLED` | Swagger UI on/off (keep `false` in production) |

**Razorpay webhook:** in the Razorpay dashboard add `https://DOMAIN/api/v1/webhooks/razorpay` with events
`payment.captured`, `payment.failed`, `refund.processed`, `refund.failed` and the same secret as `RAZORPAY_WEBHOOK_SECRET`.

**Business settings** (the owner can change prices of delivery and the delivery text in the app, the admin all of them, `PUT /api/v1/admin/settings`), defaults from SRS Section 9:

| Key | Default | SRS |
|---|---|---|
| `min_order_value` | 50.00 | OD-07 |
| `free_delivery_above` / `delivery_charge` | 200.00 / 20.00 | OD-08 |
| `delivery_charge_per_km` (every started km after the first) | 0 (off) | |
| `max_units_per_item` | 50 | VR-09 |
| `retailer_accept_timeout_min` | 5 | OD-03 |
| `customer_cancel_until` | PREPARING | OD-04 |
| `unpaid_online_auto_cancel_min` | 0 (off) | OD-05 |
| `unpaid_online_convert_to_cod` | true | OD-05 |
| `packing_minutes` + `minutes_per_km` | 10 + 4 per km | OD-01 |

Per-shop service radius (default 3 km) and pincodes are set on each retailer.

## 7. How stock is kept correct

- Two inventory levels: `farm_inventory` and `retailer_inventory`, one row per batch, with `on_hand`, `reserved`, `blocked` (and `in_transit` at the farm).
- Every change writes an insert-only row in `stock_transactions` (ledger).
- Order placement locks the shop's stock rows (`SELECT … FOR UPDATE`, fixed order), checks every line, reserves FEFO and commits in one transaction. A second order at the same moment waits and sees the reduced stock. Database `CHECK` constraints reject negative stock as a final guard.
- Orders are confirmed without waiting for payment. Payment status is separate (`PENDING`, `PAID`, `FAILED`, `REFUND_PENDING`, `REFUNDED`, `CANCELLED`).
- Farm stock leaves `on_hand` at dispatch and is held as `in_transit` until the retailer confirms receipt (SRS OD-11).
- A failed delivery keeps the eggs reserved for a same-day re-attempt; if nobody re-attempts within 12 hours the order is cancelled and stock released (OD-06). Damaged eggs are written off.

## 8. Background jobs

| Job | When |
|---|---|
| Expire batches past best-before, block their stock, alert owner/shops | every hour at :05 |
| Low-stock and near-expiry alerts (max once per 12/24 h) | every 30 min |
| Order not accepted in time → alert owner + shop, SMS to shop | every minute |
| Cancel failed deliveries not re-attempted in 12 h | every 30 min |
| Ask Razorpay about payments with no webhook after 15 min | every 5 min |
| Optional auto-cancel of unpaid online orders | every 5 min (off by default) |
| Delete old OTPs and expired refresh tokens | daily 03:30 |

The backend is meant to run as **one instance** (jobs are not cluster-aware). That is enough for the target scale.

## 9. API overview

Base path `/api/v1`, JSON, `Authorization: Bearer <token>`.

| Area | Endpoints |
|---|---|
| Auth | `POST /auth/otp/send`, `/auth/otp/verify`, `/auth/login`, `/auth/refresh`, `/auth/logout` |
| Everyone | `POST /me/devices`, `GET /me/notifications`, `POST /me/notifications/read`, `GET /public/products` |
| Customer | `/customer/profile`, `/customer/addresses`, `GET /customer/availability`, `GET /customer/shops`, `POST /customer/orders` (header `Idempotency-Key`), `GET /customer/orders[/id]`, `POST /customer/orders/{id}/cancel`, `POST /customer/orders/{id}/payments`, `POST /customer/payments/verify` |
| Retailer | `GET /retailer/me`, `/retailer/inventory`, `POST /retailer/inventory/wastage`, `/retailer/dispatches[/id]`, `POST /retailer/dispatches/{id}/receive`, `/retailer/orders[/id]`, `POST …/accept`, `POST …/status`, `POST …/cannot-fulfil`, `POST …/cod-collection`, `GET /retailer/reports/{type}` |
| Owner | `/admin/products`, `/admin/batches`, `/admin/inventory/{farm,retailers,block,unblock,write-off,adjust}`, `/admin/stock-transactions`, `/admin/retailers[/id/users]`, `/admin/dispatches[/id/dispatch,cancel,resolve]`, `/admin/orders[/id/reassign,cancel,eligible-retailers]`, `/admin/payments[/id/refund]`, `/admin/dashboard`, `/admin/reports/{sales,cod,dispatch,wastage,demand,delivery-performance,batch-trace}?format=csv`, `/admin/settings`, `/admin/customers` |
| Admin | everything of the owner, and `/admin/accounts[/id/enable,disable,password]`, `/admin/system`, `/admin/audit-logs` |
| Webhook | `POST /webhooks/razorpay` |

Full schema: Swagger UI when `API_DOCS_ENABLED=true`.

## 10. Security checklist before go-live

- [ ] `BREVO_API_KEY` and `EMAIL_FROM` set, test email received
- [ ] `SMS_PROVIDER=msg91` (not `log`), DLT templates approved
- [ ] Razorpay **live** keys and webhook secret set; test one ₹1 payment and refund
- [ ] `API_DOCS_ENABLED=false`
- [ ] `make ssl` done, `https://DOMAIN` shows a valid certificate
- [ ] Daily backup cron installed and one restore tested on another machine
- [ ] Owner password changed from the generated one and stored safely
- [ ] `.env` and `deploy/secrets/` readable only by root (`chmod 600 .env`)
