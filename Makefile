# Common commands. Run `make help`.
SHELL := /bin/bash
COMPOSE := docker compose

.PHONY: help secrets build up down restart logs ps ssl deploy backup restore test test-db monitoring shell-db health apps-get apps-check apk-customer apk-business apks preview otp

help:            ## show this help
	@grep -E '^[a-z-]+:.*##' $(MAKEFILE_LIST) | awk -F':.*## ' '{printf "  %-12s %s\n", $$1, $$2}'

secrets:         ## create .env with random passwords
	./scripts/gen-secrets.sh

build:           ## build backend and nginx images
	$(COMPOSE) build

up:              ## start mysql, backend, nginx, certbot
	$(COMPOSE) up -d

down:            ## stop everything (data is kept)
	$(COMPOSE) down

restart:         ## restart backend only
	$(COMPOSE) restart backend

logs:            ## follow backend logs
	$(COMPOSE) logs -f --tail=200 backend

ps:              ## container status
	$(COMPOSE) ps

ssl:             ## get Let's Encrypt certificate for DOMAIN
	./scripts/init-ssl.sh

deploy:          ## backup + rebuild + restart + health check
	./scripts/deploy.sh

backup:          ## database backup into ./backups
	./scripts/backup.sh

restore:         ## restore: make restore FILE=backups/xxx.sql.gz
	./scripts/restore.sh $(FILE)

monitoring:      ## start prometheus + grafana (https://DOMAIN/grafana/)
	$(COMPOSE) --profile monitoring up -d

health:          ## check API health through nginx
	@set -a; source .env; curl -fsS https://$$DOMAIN/actuator/health/readiness && echo

shell-db:        ## mysql shell
	$(COMPOSE) exec mysql sh -c 'mysql -uroot -p"$$MYSQL_ROOT_PASSWORD" "$$MYSQL_DATABASE"'

test-db:         ## start a throwaway MySQL for tests on port 3307
	docker run -d --rm --name edids-testdb -e MYSQL_ROOT_PASSWORD=test -e MYSQL_DATABASE=edids -p 3307:3306 mysql:8.4

test:            ## run backend tests against test-db (start it first with: make test-db)
	cd backend && TEST_DB_URL="$${TEST_DB_URL:-jdbc:mysql://127.0.0.1:3307/edids?useSSL=false&allowPublicKeyRetrieval=true}" mvn -B test

# ---------------------------------------------------------------- mobile apps (need Flutter, see apps/README.md)
# API address baked into the APKs. Default: DOMAIN from .env
API_BASE ?= $(shell set -a; [ -f .env ] && . ./.env; echo "https://$${DOMAIN:-localhost}/api/v1")
FLUTTER_BUILD := flutter build apk --release --split-per-abi --dart-define=API_BASE=$(API_BASE)

apps-get:        ## download Flutter packages for both apps
	cd apps/packages/edids_core && flutter pub get
	cd apps/customer_app && flutter pub get
	cd apps/business_app && flutter pub get

apps-check:      ## analyze and unit-test both apps
	cd apps/packages/edids_core && flutter analyze && flutter test
	cd apps/customer_app && flutter analyze && flutter test
	cd apps/business_app && flutter analyze && flutter test

apk-customer:    ## release APKs of the Customer App
	cd apps/customer_app && $(FLUTTER_BUILD)
	@ls -lh apps/customer_app/build/app/outputs/flutter-apk/*-release.apk

apk-business:    ## release APKs of the Business App
	cd apps/business_app && $(FLUTTER_BUILD)
	@ls -lh apps/business_app/build/app/outputs/flutter-apk/*-release.apk

apks: apk-customer apk-business ## build both apps

WEB_BUILD := flutter build web --release --dart-define=API_BASE=/api/v1 --no-web-resources-cdn --no-wasm-dry-run

preview:         ## open both apps in the browser: http://localhost:8081/customer/ and /business/
	cd apps/customer_app && $(WEB_BUILD) --base-href /customer/
	cd apps/business_app && $(WEB_BUILD) --base-href /business/
	$(COMPOSE) --profile preview up -d --build apps-web
	@echo "Customer App: http://localhost:8081/customer/"
	@echo "Business App: http://localhost:8081/business/"
	@echo "OTP codes: make otp"

otp:             ## show the latest OTP codes (dev SMS provider writes them to the log)
	@$(COMPOSE) logs --tail=500 backend | grep -o 'OTP for [0-9]* is [0-9]*' | tail -5
