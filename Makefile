# Commandes courantes du dépôt. `make` ou `make help` pour la liste.
.DEFAULT_GOAL := help
.PHONY: help check test validate-aws new-lab docx

help: ## Affiche cette aide
	@grep -E '^[a-z-]+:.*##' $(MAKEFILE_LIST) | awk -F':.*## ' '{printf "  make %-14s %s\n", $$1, $$2}'

check: ## Contrôles : JSON, tailles des politiques, conventions, shellcheck, liens, secrets
	@tools/check.sh

test: ## Teste les scripts sans compte AWS (faux aws) : liste CSV, espaces etuNN, identifiants, ateliers
	@tools/test-scripts.sh

validate-aws: ## (optionnel) Valide les politiques avec IAM Access Analyzer (identifiants AWS requis)
	@tools/validate-aws.sh

new-lab: ## Crée un atelier depuis le gabarit : make new-lab DIR=s3 NAME=S3
	@tools/nouvel-atelier.sh "$(DIR)" "$(NAME)"

docx: ## Génère labs/<LAB>/enonce/enonce.docx depuis le Markdown : make docx LAB=iam
	@test -n "$(LAB)" || { echo "Usage : make docx LAB=iam" >&2; exit 2; }
	cd labs/$(LAB)/enonce && pandoc enonce.md -f gfm+alerts -o enonce.docx
