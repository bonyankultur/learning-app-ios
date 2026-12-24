provision: ## Environment setup
	@git config commit.template .gitcommit
	@brew config && brew update
	@brew bundle

provision-ci: ## CI environment setup
	@brew install "xcodegen"

sync: ## xproj file generation
	@echo 🟡 Running xcodegen
	@cd Core; xcodegen
	@cd Teacher; xcodegen
	@cd Parent; xcodegen
	@cd Student; xcodegen

sync-ci: ## CI specific xproj file generation
	@echo 🟡 Running xcodegen
	@cd Core; xcodegen
	@cd Teacher; xcodegen --spec "project-ci.yml"
	@cd Parent; xcodegen --spec "project-ci.yml"
	@cd Student; xcodegen --spec "project-ci.yml"
