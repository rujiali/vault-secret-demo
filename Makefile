# Secret Management Demo — friendly front door.
#   make up        bring the whole stack up (hardcoded mode)
#   make hardcoded | make kv | make dynamic     flip the app's strategy
#   make leak      show the hardcoded password in the repo
#   make audit     stream Vault's audit log            (run in its own pane)
#   make watch     watch Postgres roles appear/expire  (run in its own pane)
#   make revoke    revoke all dynamic leases (breach drill)
#   make stolen    leaked-credential side-by-side: static works / dynamic dead
#   make psql      open a psql shell
#   make down      tear everything down (removes volumes)

MODE ?= hardcoded

.PHONY: up down hardcoded kv dynamic leak audit watch revoke stolen logs psql clean

up:
	@./scripts/preflight.sh
	SECRET_MODE=$(MODE) podman-compose up -d --build
	@echo
	@echo ">>> Stack is starting. App:   http://localhost:8080"
	@echo ">>> Vault UI: http://localhost:8200  (token: root)"
	@echo ">>> First run pulls the Enterprise image + builds the app; give it ~60s."

down:
	podman-compose down -v

hardcoded: ; ./scripts/mode.sh hardcoded
kv:        ; ./scripts/mode.sh kv
dynamic:   ; ./scripts/mode.sh dynamic

leak:   ; ./scripts/show-hardcoded-leak.sh
audit:  ; ./scripts/audit-tail.sh
watch:  ; ./scripts/watch-roles.sh
revoke: ; ./scripts/revoke.sh
stolen: ; ./scripts/leaked-credential.sh

logs:
	podman-compose logs -f app

psql:
	podman exec -it sm-postgres psql -U postgres -d demoapp

clean: down
	@echo "Removed containers and volumes."
