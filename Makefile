SHELL := /bin/bash
.DEFAULT_GOAL := help
V := scripts/verify

.PHONY: check help doctor gen db-start db-stop verify verify-static verify-db verify-functions verify-core verify-app verify-assets e2e

help: ## コマンド一覧
	@grep -E '^[a-z-]+:.*## ' $(MAKEFILE_LIST) | awk -F':.*## ' '{printf "  %-18s %s\n", $$1, $$2}'

doctor: ## 必要ツールの確認
	@$(V)/doctor.sh

gen: ## XcodeGen で Xcode プロジェクト生成
	@$(V)/gen.sh

db-start: ## ローカル Supabase 起動
	@$(V)/db-start.sh

db-stop: ## ローカル Supabase 停止
	@cd supabase && supabase stop

check: ## 試作品の合格判定（秘密情報 + 組み立て。例: make check A="db app"）
	@$(V)/check.sh $(A)

verify: ## 全テスト（試作品では使わない）
	@$(V)/all.sh

verify-static: ## swiftlint + gitleaks + ハーネス自己検査
	@$(V)/static.sh

verify-db: ## migrations + pgTAP
	@$(V)/db.sh

verify-functions: ## Edge Functions の lint / check / test
	@$(V)/functions.sh

verify-core: ## StampCore の swift test
	@$(V)/core.sh

verify-app: ## xcodebuild build + test（シミュレーター）
	@$(V)/app.sh

verify-assets: ## 素材の形式・サイズ検査
	@$(V)/assets.sh

e2e: ## UI テスト + スクリーンショット（artifacts/screenshots）
	@$(V)/e2e.sh
