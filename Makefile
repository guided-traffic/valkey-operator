# Image URL to use for building/pushing image targets
IMG ?= guidedtraffic/valkey-operator:latest

# ENVTEST_K8S_VERSION refers to the version of kubebuilder assets to be downloaded by envtest binary.
ENVTEST_K8S_VERSION = 1.29.0

# Go commands
GOCMD = go
GOTEST = $(GOCMD) test
GOFMT = gofmt

# Coverage directory
COVERAGE_DIR = coverage

# Get the currently used golang install path (in GOPATH/bin, unless GOBIN is set)
ifeq (,$(shell go env GOBIN))
GOBIN=$(shell go env GOPATH)/bin
else
GOBIN=$(shell go env GOBIN)
endif

# Setting SHELL to bash allows bash commands like 'source' to be used
SHELL = /usr/bin/env bash -o pipefail
.SHELLFLAGS = -ec

LOCALBIN ?= $(shell pwd)/bin
## Tool Binaries
# Each path carries its tool's version (defined below; these variables expand
# lazily). go-install-tool installs only when its file is missing -- make may run
# the recipe more often, because $(LOCALBIN) is a normal prerequisite and newer
# than the tools, but the [ -f ] guard skips it -- so an unversioned
# bin/controller-gen survived the bump to v0.22.0 and kept stamping v0.21.0 into
# the CRDs, and the "Generated Manifests Up To Date" job failed on a tree
# regenerated locally. With the version in the name, a bump is a missing file and
# installs itself (docs/adr/0017-test-and-ci-policy.md, D49).
KUSTOMIZE ?= $(LOCALBIN)/kustomize-$(KUSTOMIZE_VERSION)
CONTROLLER_GEN ?= $(LOCALBIN)/controller-gen-$(CONTROLLER_GEN_VERSION)
ENVTEST ?= $(LOCALBIN)/setup-envtest-$(ENVTEST_VERSION)
GOLANGCI_LINT ?= $(LOCALBIN)/golangci-lint-$(GOLANGCI_LINT_VERSION)
GOCYCLO ?= $(LOCALBIN)/gocyclo-$(GOCYCLO_VERSION)
GOSEC ?= $(LOCALBIN)/gosec-$(GOSEC_VERSION)
GOVULNCHECK ?= $(LOCALBIN)/govulncheck-$(GOVULNCHECK_VERSION)

## Tool Versions
# renovate: datasource=go depName=sigs.k8s.io/kustomize/kustomize/v5
KUSTOMIZE_VERSION ?= v5.8.3
# renovate: datasource=go depName=sigs.k8s.io/controller-tools/cmd/controller-gen
CONTROLLER_GEN_VERSION ?= v0.23.0
# renovate: datasource=go depName=sigs.k8s.io/controller-runtime/tools/setup-envtest
ENVTEST_VERSION ?= release-0.19
# renovate: datasource=go depName=github.com/golangci/golangci-lint/v2/cmd/golangci-lint
GOLANGCI_LINT_VERSION ?= v2.16.0
# renovate: datasource=go depName=github.com/fzipp/gocyclo/cmd/gocyclo
GOCYCLO_VERSION ?= v0.6.0
# gosec runs on an upstream commit until the release after v2.29.0. That release
# is built against golang.org/x/tools v0.49.0, which reads export data up to
# version 4; Go 1.27.2 writes version 5 (x/tools v0.50.0), so every package
# failed to load and the scan failed without a finding. The pseudo-version is
# semver, and Renovate moves it onto the next release like any other pin
# (docs/adr/0017-test-and-ci-policy.md, D58).
# renovate: datasource=go depName=github.com/securego/gosec/v2/cmd/gosec
GOSEC_VERSION ?= v2.31.0
# renovate: datasource=go depName=golang.org/x/vuln/cmd/govulncheck
GOVULNCHECK_VERSION ?= v1.11.0

.PHONY: all
all: build

##@ General

.PHONY: help
help: ## Display this help.
	@awk 'BEGIN {FS = ":.*##"; printf "\nUsage:\n  make \033[36m<target>\033[0m\n"} /^[a-zA-Z_0-9-]+:.*?##/ { printf "  \033[36m%-15s\033[0m %s\n", $$1, $$2 } /^##@/ { printf "\n\033[1m%s\033[0m\n", substr($$0, 5) } ' $(MAKEFILE_LIST)

##@ Development

.PHONY: fmt
fmt: ## Run go fmt against code.
	@echo "Formatting code..."
	$(GOFMT) -s -w .

.PHONY: vet
vet: ## Run go vet against code.
	go vet ./...

.PHONY: lint
lint: golangci-lint ## Run linting.
	@echo "Running static analysis..."
	go vet ./...
	$(GOFMT) -l .
	$(GOLANGCI_LINT) run --timeout=5m

.PHONY: cyclo
cyclo: $(GOCYCLO) ## Run cyclomatic complexity analysis.
	@echo "Running cyclomatic complexity analysis (threshold: $(CYCLO_THRESHOLD))..."
	@$(GOCYCLO) -over $(CYCLO_THRESHOLD) -ignore "_test.go|zz_generated" . && echo "✅ All functions are below complexity threshold $(CYCLO_THRESHOLD)" || (echo "❌ Functions above complexity threshold $(CYCLO_THRESHOLD) found!" && $(GOCYCLO) -over $(CYCLO_THRESHOLD) -ignore "_test.go|zz_generated" . && exit 1)

.PHONY: cyclo-report
cyclo-report: $(GOCYCLO) ## Show full cyclomatic complexity report (including tests).
	@echo "Cyclomatic complexity report (sorted by complexity):"
	@$(GOCYCLO) -top 20 .

.PHONY: lint-fix
lint-fix: golangci-lint ## Run golangci-lint linter and perform fixes.
	$(GOLANGCI_LINT) run --fix

.PHONY: test
test: fmt vet envtest ## Run tests.
	KUBEBUILDER_ASSETS="$(shell $(ENVTEST) use $(ENVTEST_K8S_VERSION) --bin-dir $(LOCALBIN) -p path)" go test ./... -coverprofile cover.out

# No -short: it used to gate eight tests in internal/controller behind
# testing.Short(), and since CI runs test-unit-coverage they were skipped
# everywhere automated - three of them had been failing unnoticed. Without the
# flag a testing.Short() gate can never silently remove a test from CI again.
.PHONY: test-unit
test-unit: envtest ## Run unit tests only.
	@echo "Running unit tests..."
	KUBEBUILDER_ASSETS="$(shell $(ENVTEST) use $(ENVTEST_K8S_VERSION) --bin-dir $(LOCALBIN) -p path)" $(GOTEST) -v ./...

.PHONY: test-unit-coverage
test-unit-coverage: envtest ## Run unit tests with coverage.
	@echo "Running unit tests with coverage..."
	@mkdir -p $(COVERAGE_DIR)
	KUBEBUILDER_ASSETS="$(shell $(ENVTEST) use $(ENVTEST_K8S_VERSION) --bin-dir $(LOCALBIN) -p path)" $(GOTEST) -v -coverprofile=$(COVERAGE_DIR)/unit.out -covermode=atomic ./...

.PHONY: test-integration
test-integration: envtest ## Run integration tests only.
	@echo "Running integration tests..."
	KUBEBUILDER_ASSETS="$(shell $(ENVTEST) use $(ENVTEST_K8S_VERSION) --bin-dir $(LOCALBIN) -p path)" $(GOTEST) -v -tags=integration -count=1 -timeout=60m ./test/integration/...

.PHONY: test-integration-coverage
test-integration-coverage: envtest ## Run integration tests with coverage.
	@echo "Running integration tests with coverage..."
	@mkdir -p $(COVERAGE_DIR)
	KUBEBUILDER_ASSETS="$(shell $(ENVTEST) use $(ENVTEST_K8S_VERSION) --bin-dir $(LOCALBIN) -p path)" $(GOTEST) -v -tags=integration -count=1 -timeout=60m -coverprofile=$(COVERAGE_DIR)/integration.out -covermode=atomic -coverpkg=./... ./test/integration/...

# E2E_RUN optionally narrows the E2E run to matching test names, e.g.
#   make test-e2e E2E_RUN='TestE2E_AntiAffinity|TestE2E_PodDisruptionBudget'
# CI uses it for the multi-node leg, which re-runs only the node-shape-sensitive
# scenarios on a control-plane + 3 workers cluster.
E2E_RUN ?=

# E2E_VALKEY_LINE picks the pinned Valkey line the E2E suite runs against: empty
# or 9 for the current Valkey 9 release, 8 for the current Valkey 8 one, 9-alpine for
# the Alpine variant of the current Valkey 9 release.
# E2E_VALKEY_IMAGE names an image directly and wins over the line.
#
# Both pins live in test/testimages/images.go and are kept current by Renovate.
# Neither this file nor the workflow carries a copy of them, deliberately: a second
# copy that lags turns a leg green while it tests the wrong line.
E2E_VALKEY_LINE ?=
E2E_VALKEY_IMAGE ?=

.PHONY: test-image-tools
test-image-tools: ## Verify the pinned Valkey images contain every tool the generated scripts execute (needs docker, no cluster).
	@echo "Checking the pinned Valkey images for the tools the operator executes in them..."
	$(GOTEST) -v -tags=imagetools -count=1 -timeout=15m ./test/imagetools/...

.PHONY: test-release-tooling
test-release-tooling: ## Verify the semantic-release dependency set renders release notes (needs node+npm, no cluster).
	@echo "Checking the semantic-release dependency set renders release notes..."
	npm ci --engine-strict --no-audit --no-fund
	node hack/verify-release-tooling.mjs

# -parallel=8: at most eight E2E tests at once, locally and in CI. Without it go test
# runs GOMAXPROCS of them (32 on a CI runner node, nearly the whole suite), and a
# single Kind node reaches its kubelet's 110-pod limit: new pods are refused ("Too
# many pods") and running test pods are preempted for critical ones
# (docs/adr/0017-test-and-ci-policy.md, D31).
.PHONY: test-e2e
test-e2e: ## Run E2E tests against a running Kind cluster, eight at a time (E2E_RUN filters by test name).
	@echo "Running E2E tests..."
	E2E_VALKEY_LINE=$(E2E_VALKEY_LINE) E2E_VALKEY_IMAGE=$(E2E_VALKEY_IMAGE) \
		$(GOTEST) -v -tags=e2e -count=1 -parallel=8 -timeout=30m $(if $(E2E_RUN),-run '$(E2E_RUN)') ./test/e2e/...

# E2E_UPGRADE_FROM is the released chart version the fleet-upgrade E2E provisions
# its clusters on before upgrading to the local chart. Keep it at the version the
# production fleet actually runs, so the test measures the upgrade that is due.
E2E_UPGRADE_FROM ?= 1.10.48

.PHONY: test-e2e-fleet-upgrade
test-e2e-fleet-upgrade: ## Run the fleet-upgrade E2E (installs $(E2E_UPGRADE_FROM), then upgrades to the local chart).
	@echo "Running fleet-upgrade E2E (from chart $(E2E_UPGRADE_FROM))..."
	E2E_UPGRADE_FROM=$(E2E_UPGRADE_FROM) E2E_UPGRADE_TO_IMAGE=$(E2E_IMG) \
		$(GOTEST) -v -tags=e2e,fleetupgrade -count=1 -timeout=45m -run TestE2E_FleetUpgrade ./test/e2e/...

.PHONY: test-e2e-helm
test-e2e-helm: build ## Run Helm migration E2E test (requires running Kind cluster with operator).
	@echo "Running Helm migration E2E test..."
	MANAGER_BINARY=./bin/manager $(GOTEST) -v -tags=e2e,e2e_helm -count=1 -timeout=10m -run TestE2E_Migrate ./test/e2e/...

.PHONY: kind-create
kind-create: ## Create a Kind cluster for local testing (control-plane + 3 workers).
	@echo "Creating Kind cluster..."
	@mkdir -p tmp
	@printf 'kind: Cluster\napiVersion: kind.x-k8s.io/v1alpha4\nname: valkey-operator-test\nnodes:\n- role: control-plane\n- role: worker\n- role: worker\n- role: worker\n' > tmp/kind-config.yaml
	kind create cluster --config tmp/kind-config.yaml --wait 300s

.PHONY: kind-delete
kind-delete: ## Delete the Kind test cluster.
	@echo "Deleting Kind cluster..."
	-kind delete cluster --name valkey-operator-test

.PHONY: kind-load
kind-load: docker-build ## Build and load the operator image into Kind.
	@echo "Loading image into Kind cluster..."
	kind load docker-image ${IMG} --name valkey-operator-test

.PHONY: cert-manager-install
cert-manager-install: ## Install cert-manager into the cluster.
	@echo "Installing cert-manager..."
	kubectl apply -f https://github.com/cert-manager/cert-manager/releases/download/v1.17.2/cert-manager.yaml
	@echo "Waiting for cert-manager to be ready..."
	kubectl wait --for=condition=Available deployment/cert-manager -n cert-manager --timeout=120s
	kubectl wait --for=condition=Available deployment/cert-manager-webhook -n cert-manager --timeout=120s
	kubectl wait --for=condition=Available deployment/cert-manager-cainjector -n cert-manager --timeout=120s
	@echo "Creating self-signed ClusterIssuer..."
	@sleep 5
	@kubectl apply -f test/e2e/testdata/cert-manager-issuer.yaml

E2E_IMG ?= valkey-operator:test

.PHONY: e2e-local
e2e-local: kind-create cert-manager-install ## Run full E2E test locally with Kind.
	@echo "Building E2E image..."
	docker build -f Containerfile -t $(E2E_IMG) .
	@echo "Loading E2E image into Kind cluster..."
	kind load docker-image $(E2E_IMG) --name valkey-operator-test
	@echo "Installing operator via Helm..."
	helm install valkey-operator deploy/helm/valkey-operator \
		--namespace valkey-operator-system \
		--create-namespace \
		--values test/e2e/helm-values.yaml \
		--wait \
		--timeout 120s
	@echo "Running E2E tests..."
	$(MAKE) test-e2e
	@echo "Cleaning up..."
	$(MAKE) kind-delete

.PHONY: e2e-fleet-upgrade-local
e2e-fleet-upgrade-local: kind-create cert-manager-install ## Run the fleet-upgrade E2E locally with Kind.
	@echo "Building E2E image..."
	docker build -f Containerfile -t $(E2E_IMG) .
	@echo "Loading E2E image into Kind cluster..."
	kind load docker-image $(E2E_IMG) --name valkey-operator-test
	@echo "Running fleet-upgrade E2E..."
	@# No Helm install here on purpose: the test installs the previous release
	@# itself and then performs the upgrade, so it owns both ends of the change.
	$(MAKE) test-e2e-fleet-upgrade
	@echo "Cleaning up..."
	$(MAKE) kind-delete

.PHONY: test-coverage
test-coverage: test ## Run tests and show coverage report.
	go tool cover -html=cover.out -o coverage.html

.PHONY: coverage
coverage: envtest ## Generate test coverage report.
	@echo "Generating coverage report..."
	@mkdir -p $(COVERAGE_DIR)
	KUBEBUILDER_ASSETS="$(shell $(ENVTEST) use $(ENVTEST_K8S_VERSION) --bin-dir $(LOCALBIN) -p path)" $(GOTEST) -coverprofile=$(COVERAGE_DIR)/coverage.out ./...
	$(GOCMD) tool cover -html=$(COVERAGE_DIR)/coverage.out -o $(COVERAGE_DIR)/coverage.html
	$(GOCMD) tool cover -func=$(COVERAGE_DIR)/coverage.out > $(COVERAGE_DIR)/coverage.txt
	@echo "Coverage report generated at $(COVERAGE_DIR)/coverage.html"
	@echo "Coverage summary:"
	@grep "total:" $(COVERAGE_DIR)/coverage.txt

.PHONY: coverage-ci
coverage-ci: envtest ## Generate CI coverage report.
	@echo "Generating CI coverage report..."
	@mkdir -p $(COVERAGE_DIR)
	KUBEBUILDER_ASSETS="$(shell $(ENVTEST) use $(ENVTEST_K8S_VERSION) --bin-dir $(LOCALBIN) -p path)" $(GOTEST) -coverprofile=$(COVERAGE_DIR)/coverage.out ./...
	$(GOCMD) tool cover -func=$(COVERAGE_DIR)/coverage.out > $(COVERAGE_DIR)/coverage.txt
	@grep "total:" $(COVERAGE_DIR)/coverage.txt
.PHONY: coverage-merge
coverage-merge: ## Merge unit and integration coverage profiles.
	@echo "Merging coverage profiles..."
	@mkdir -p $(COVERAGE_DIR)
	@# Install gocovmerge if not present
	@which gocovmerge > /dev/null || (echo "Installing gocovmerge..." && go install github.com/wadey/gocovmerge@latest)
	@# Merge coverage files
	gocovmerge $(COVERAGE_DIR)/unit.out $(COVERAGE_DIR)/integration.out > $(COVERAGE_DIR)/combined.out
	$(GOCMD) tool cover -func=$(COVERAGE_DIR)/combined.out > $(COVERAGE_DIR)/combined.txt
	@echo "Combined coverage:"
	@grep "total:" $(COVERAGE_DIR)/combined.txt

.PHONY: coverage-json
coverage-json: ## Generate coverage badge JSON for shields.io.
	@echo "Generating coverage badge JSON..."
	@mkdir -p .github/badges
	@COVERAGE=$$(grep "total:" $(COVERAGE_DIR)/combined.txt | awk '{print $$3}' | sed 's/%//'); \
	COLOR="red"; \
	if [ $$(echo "$$COVERAGE >= 80" | bc -l) -eq 1 ]; then COLOR="brightgreen"; \
	elif [ $$(echo "$$COVERAGE >= 60" | bc -l) -eq 1 ]; then COLOR="green"; \
	elif [ $$(echo "$$COVERAGE >= 40" | bc -l) -eq 1 ]; then COLOR="yellow"; \
	elif [ $$(echo "$$COVERAGE >= 20" | bc -l) -eq 1 ]; then COLOR="orange"; \
	fi; \
	echo "{\"schemaVersion\":1,\"label\":\"coverage\",\"message\":\"$$COVERAGE%\",\"color\":\"$$COLOR\"}" > .github/badges/coverage.json
	@echo "Badge JSON created at .github/badges/coverage.json"
	@cat .github/badges/coverage.json

##@ Security

.PHONY: gosec
gosec: $(GOSEC) ## Run gosec security scan.
	@echo "Running gosec security scan..."
	GOFLAGS="-buildvcs=false -p=$(GOSEC_CONCURRENCY)" GOMEMLIMIT=$(GOSEC_MEMLIMIT) $(GOSEC) -concurrency=$(GOSEC_CONCURRENCY) ./...

.PHONY: vuln
vuln: $(GOVULNCHECK) ## Check for vulnerabilities.
	@echo "Checking for vulnerabilities..."
	GOFLAGS="-buildvcs=false" $(GOVULNCHECK) ./...

##@ Code Generation

HELM_CHART_DIR = deploy/helm/valkey-operator
CRD_HELM_TARGET = $(HELM_CHART_DIR)/templates/crd.yaml

.PHONY: sync-helm-crd
sync-helm-crd: ## Sync generated CRDs into Helm chart (single source of truth: config/crd/bases/).
	@echo "Syncing CRDs to Helm chart..."
	@echo "# Generated - do not edit manually. Use 'make sync-helm-crd'." > $(CRD_HELM_TARGET)
	@for crd in config/crd/bases/*.yaml; do \
		if [ -f "$$crd" ]; then \
			echo "---" >> $(CRD_HELM_TARGET); \
			cat "$$crd" >> $(CRD_HELM_TARGET); \
		fi; \
	done
	@echo "CRDs synced to $(CRD_HELM_TARGET)"

##@ Build

.PHONY: build
build: fmt vet ## Build manager binary.
	go build -o bin/manager cmd/main.go

.PHONY: run
run: fmt vet ## Run a controller from your host.
	go run ./cmd/main.go --zap-log-level=debug

.PHONY: generate-all
generate-all: manifests generate sync-helm-crd ## Regenerate CRD, DeepCopy code, and sync Helm chart. Run this after any api/v1/ type change.

# Renovate runs this target on the branches that change an input of the generators
# (renovate.json postUpgradeTasks, docs/adr/0017-test-and-ci-policy.md, D63).
# k8s.io/pod-security-admission is a direct dependency that controller-runtime does not
# require, so nothing else moves it when a controller-runtime minor raises k8s.io/api.
.PHONY: renovate-regenerate
renovate-regenerate: ## Align k8s.io/pod-security-admission with k8s.io/api, then regenerate (run by Renovate).
	go get k8s.io/pod-security-admission@$$(go list -m -f '{{.Version}}' k8s.io/api)
	go mod tidy
	$(MAKE) generate-all

.PHONY: docker-build
docker-build: generate-all ## Build docker image with the manager (regenerates CRD and DeepCopy first).
	docker build -f Containerfile -t ${IMG} .

.PHONY: docker-push
docker-push: ## Push docker image with the manager.
	docker push ${IMG}

.PHONY: docker-buildx
docker-buildx: ## Build and push docker image for cross-platform support.
	- docker buildx create --name project-builder
	docker buildx use project-builder
	docker buildx build -f Containerfile --push --platform=linux/amd64,linux/arm64 --tag ${IMG} .
	docker buildx rm project-builder

##@ Deployment

ifndef ignore-not-found
  ignore-not-found = false
endif

.PHONY: install
install: kustomize ## Install CRDs into the K8s cluster specified in ~/.kube/config.
	$(KUSTOMIZE) build config/rbac | kubectl apply -f -

.PHONY: uninstall
uninstall: kustomize ## Uninstall CRDs from the K8s cluster specified in ~/.kube/config.
	$(KUSTOMIZE) build config/rbac | kubectl delete --ignore-not-found=$(ignore-not-found) -f -

.PHONY: deploy
deploy: kustomize ## Deploy controller to the K8s cluster specified in ~/.kube/config.
	cd config/manager && $(KUSTOMIZE) edit set image controller=${IMG}
	$(KUSTOMIZE) build config/default | kubectl apply -f -

.PHONY: undeploy
undeploy: kustomize ## Undeploy controller from the K8s cluster specified in ~/.kube/config.
	$(KUSTOMIZE) build config/default | kubectl delete --ignore-not-found=$(ignore-not-found) -f -

##@ Dependencies

## Location to install dependencies to
$(LOCALBIN):
	mkdir -p $(LOCALBIN)

# gosec defaults its concurrency to the CPU count and lets the Go toolchain fan
# out one compiler per core while loading the (large) k8s dependency graph. On
# the self-hosted runners, where all CI jobs share one machine, that peaks at
# ~10 GB and gets the runner OOM-killed. Bounding both knobs keeps the peak at
# ~2.5 GB without changing the findings or the runtime.
GOSEC_CONCURRENCY ?= 4
GOSEC_MEMLIMIT ?= 1GiB

# Cyclomatic complexity threshold (recommended: 10-15)
CYCLO_THRESHOLD ?= 15

.PHONY: kustomize
kustomize: $(KUSTOMIZE) ## Download kustomize locally if necessary.
$(KUSTOMIZE): $(LOCALBIN)
	$(call go-install-tool,$(KUSTOMIZE),sigs.k8s.io/kustomize/kustomize/v5,$(KUSTOMIZE_VERSION))

.PHONY: controller-gen
controller-gen: $(CONTROLLER_GEN) ## Download controller-gen locally if necessary.
$(CONTROLLER_GEN): $(LOCALBIN)
	$(call go-install-tool,$(CONTROLLER_GEN),sigs.k8s.io/controller-tools/cmd/controller-gen,$(CONTROLLER_GEN_VERSION))

.PHONY: generate
generate: controller-gen ## Generate code containing DeepCopy, DeepCopyInto, and DeepCopyObject implementations.
	$(CONTROLLER_GEN) object:headerFile="hack/boilerplate.go.txt" paths="./..."

.PHONY: manifests
manifests: controller-gen ## Generate ClusterRole and CustomResourceDefinition objects, then sync the CRDs into the Helm chart.
	$(CONTROLLER_GEN) rbac:roleName=valkey-operator-role crd paths="./..." output:crd:artifacts:config=config/crd/bases output:rbac:artifacts:config=config/rbac
	$(MAKE) sync-helm-crd

.PHONY: envtest
envtest: $(ENVTEST) ## Download setup-envtest locally if necessary.
$(ENVTEST): $(LOCALBIN)
	$(call go-install-tool,$(ENVTEST),sigs.k8s.io/controller-runtime/tools/setup-envtest,$(ENVTEST_VERSION))

.PHONY: golangci-lint
golangci-lint: $(GOLANGCI_LINT) ## Download golangci-lint locally if necessary.
$(GOLANGCI_LINT): $(LOCALBIN)
	$(call go-install-tool,$(GOLANGCI_LINT),github.com/golangci/golangci-lint/v2/cmd/golangci-lint,$(GOLANGCI_LINT_VERSION))

# gocyclo, gosec and govulncheck install into $(LOCALBIN) like every other tool
# rather than into GOBIN: the previous `which <tool> || go install` probed PATH
# but installed into GOPATH/bin, so on any machine where that is not on PATH the
# target reinstalled on every run and then failed with "command not found" -
# and where it was on PATH, a stale binary shadowed the pinned version forever.
$(GOCYCLO): $(LOCALBIN)
	$(call go-install-tool,$(GOCYCLO),github.com/fzipp/gocyclo/cmd/gocyclo,$(GOCYCLO_VERSION))

$(GOSEC): $(LOCALBIN)
	$(call go-install-tool,$(GOSEC),github.com/securego/gosec/v2/cmd/gosec,$(GOSEC_VERSION))

$(GOVULNCHECK): $(LOCALBIN)
	$(call go-install-tool,$(GOVULNCHECK),golang.org/x/vuln/cmd/govulncheck,$(GOVULNCHECK_VERSION))

# go-install-tool 'go install's a package into $(LOCALBIN) under the versioned
# path its variable names. $1 - target path, ending in -$3; $2 - package;
# $3 - version. go install names the binary after the package, so it installs
# into a directory of its own and is moved onto the versioned path from there.
define go-install-tool
@[ -f $(1) ] || { \
set -e; \
package=$(2)@$(3) ;\
echo "Downloading $${package}" ;\
rm -rf $(1).install ;\
GOBIN=$(1).install go install $${package} ;\
mv $(1).install/$$(basename $(patsubst %-$(3),%,$(1))) $(1) ;\
rm -rf $(1).install ;\
}
endef
