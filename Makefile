# Common commands. Run `make help`.
SHELL := /bin/bash
COMPOSE := docker compose

.PHONY: help secrets build up down restart logs ps ssl deploy backup restore test test-db monitoring shell-db health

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
