# Changelog

## [0.13.0](https://github.com/jgnagy/metatron/compare/metatron/v0.12.0...metatron/v0.13.0) (2026-12-07)


### ⚠ BREAKING CHANGES

* Migrated templates validate on render by default; invalid manifests that previously rendered now raise. Set `Metatron::Template.validate = false` (or pass `render(validate: false)`) to restore the previous behavior.

### Features

* add resource versioning framework ([1958e47](https://github.com/jgnagy/metatron/commit/1958e474b144ebbdb9c0e8d19a8938d1b0462cf3))
* add validation escape hatch (validation stays on by default) ([ade58e8](https://github.com/jgnagy/metatron/commit/ade58e8116a40946253819bd4c5ebf43768ae068))
* allow matchExpressions in the Deployment selector ([26c1ea8](https://github.com/jgnagy/metatron/commit/26c1ea8d183f279880784e730bc569de7c490150))
* validate Deployment against the version registry ([28159c3](https://github.com/jgnagy/metatron/commit/28159c3d97dfb90fdc63186c8e1eed877b54f330))


### Bug Fixes

* address review findings in the versioning framework ([295a6ae](https://github.com/jgnagy/metatron/commit/295a6ae33d83e822194aa57b4b24b034a188c015))
* render NetworkPolicy with networking.k8s.io/v1 ([37fb2b8](https://github.com/jgnagy/metatron/commit/37fb2b8d43a7fa303b4b07054b917efbcdef074a))
* render NetworkPolicy with networking.k8s.io/v1 ([e4b73c5](https://github.com/jgnagy/metatron/commit/e4b73c5aa99bdf517d6a7343b969443ead506d7c))

## [0.12.0](https://github.com/jgnagy/metatron/compare/metatron/v0.11.5...metatron/v0.12.0) (2026-11-11)


### ⚠ BREAKING CHANGES

* Metatron now requires Ruby 3.4 or newer.

### Features

* require Ruby 3.4+ and target Ruby 4.0.9 ([e0d94be](https://github.com/jgnagy/metatron/commit/e0d94bebd307f2dcfa54b85042c067a241652692))

## [0.11.5](https://github.com/jgnagy/metatron/compare/metatron/v0.11.4...metatron/v0.11.5) (2026-11-11)


### Features

* add k3d/Metacontroller integration harness ([953e331](https://github.com/jgnagy/metatron/commit/953e331fcaee3ee0a2a949582aacd821e01bace4))
* add k3d/Metacontroller integration harness ([16bd24a](https://github.com/jgnagy/metatron/commit/16bd24aa2e3b4202ce2f58e27baa59305286fd08))
* add name validation to Template base class (closes [#15](https://github.com/jgnagy/metatron/issues/15)) ([#102](https://github.com/jgnagy/metatron/issues/102)) ([caabdef](https://github.com/jgnagy/metatron/commit/caabdefbe87e92800adfb53a830674e631079b54))
* **security:** controller-level request body cap (M-1) ([c263e14](https://github.com/jgnagy/metatron/commit/c263e14700ecca7263f82f8a2666df887261b316))
* **security:** opt-in auth + body-limit middleware, controller exception boundary ([481d44c](https://github.com/jgnagy/metatron/commit/481d44cfc1782ffb7a223d4da12fe7d7ec280d05))
* **security:** webhook auth, request body cap, exception boundary — best of both ([dd60c8a](https://github.com/jgnagy/metatron/commit/dd60c8a1324b398031fa56b0a160e36012764576))


### Bug Fixes

* **deps:** raise gemspec floors past CVE-vulnerable rack/json, add bundler-audit CI ([c9e5ab0](https://github.com/jgnagy/metatron/commit/c9e5ab0c88eba4622c528d29273385f4ef86cf02))
* **deps:** raise gemspec floors past CVE-vulnerable rack/json, add bundler-audit CI ([5a3ed39](https://github.com/jgnagy/metatron/commit/5a3ed39c6b8a94e768c447d7cf2849e5b0df2e53))
* return 304 for matched ETags ([c38da6f](https://github.com/jgnagy/metatron/commit/c38da6f8b60681fd56096e6c3591d967698dfadd))

## [0.11.4](https://github.com/jgnagy/metatron/compare/metatron/v0.11.3...metatron/v0.11.4) (2026-07-06)


### Features

* add HorizontalPodAutoscaler template ([5999ba9](https://github.com/jgnagy/metatron/commit/5999ba94f02ec4e2861bcef696bed7fa44748b9d))
* add HorizontalPodAutoscaler template (closes [#31](https://github.com/jgnagy/metatron/issues/31)) ([a828211](https://github.com/jgnagy/metatron/commit/a828211a21b5b1230fefe21472fda5b00c3f0a34))


### Bug Fixes

* raise minimum Ruby version to 3.3 (EOL cleanup) ([3c1a94f](https://github.com/jgnagy/metatron/commit/3c1a94f77d5641239d370e9a1e5390077ebe8e90))
* raise minimum Ruby version to 3.3 (EOL cleanup) ([9b01b86](https://github.com/jgnagy/metatron/commit/9b01b86dbca32e4c412e9ac753907cc7c026731f))

## [0.11.3](https://github.com/jgnagy/metatron/compare/metatron/v0.11.2...metatron/v0.11.3) (2026-02-27)


### Features

* add Gateway API resource templates (closes [#92](https://github.com/jgnagy/metatron/issues/92)) ([9820f78](https://github.com/jgnagy/metatron/commit/9820f786dfeff6148d6e5c81e46c628d8f5ca697))

## [0.11.2](https://github.com/jgnagy/metatron/compare/metatron/v0.11.1...metatron/v0.11.2) (2025-06-18)


### Features

* Add additional features to cron job template ([5585c58](https://github.com/jgnagy/metatron/commit/5585c58148ce45c222a58b50a420979d4ae672cb))

## [0.11.1](https://github.com/jgnagy/metatron/compare/metatron/v0.11.0...metatron/v0.11.1) (2025-04-11)


### Features

* **templates:** add volume snapshot and content ([b969ce6](https://github.com/jgnagy/metatron/commit/b969ce6dc93503eb08c15d72356691acf88f7db9))

## [0.11.0](https://github.com/jgnagy/metatron/compare/metatron/v0.10.1...metatron/v0.11.0) (2025-03-28)


### ⚠ BREAKING CHANGES

* **templates:** secret now base64 encodes
* **templates:** omit attribute when default

### Code Refactoring

* **templates:** omit attribute when default ([0add60c](https://github.com/jgnagy/metatron/commit/0add60c5ef9faca5e1c7be050415ef3a1f15227b))
* **templates:** secret now base64 encodes ([3d263ec](https://github.com/jgnagy/metatron/commit/3d263ec85b9d7e87b987c2fcf4c6fc9664eb84d6))

## [0.10.1](https://github.com/jgnagy/metatron/compare/metatron/v0.10.0...metatron/v0.10.1) (2025-03-21)


### Features

* **misc:** allow ping controller usage as class ([60048f3](https://github.com/jgnagy/metatron/commit/60048f3905959bf4193254e9e3f3800298cbc494))

## [0.10.0](https://github.com/jgnagy/metatron/compare/metatron/v0.9.0...metatron/v0.10.0) (2025-03-19)


### ⚠ BREAKING CHANGES

* **templates:** pod match labels are distinct
* **templates:** allow overriding base labels

### Features

* **templates:** allow overriding base labels ([ba3d4c2](https://github.com/jgnagy/metatron/commit/ba3d4c2813518a5b9bb845700656b2ce67321369))
* **templates:** pod match labels are distinct ([82b59d0](https://github.com/jgnagy/metatron/commit/82b59d0d93cbf1c4423895f20351e2b73d6057e0))

## [0.9.0](https://github.com/jgnagy/metatron/compare/metatron-v0.8.8...metatron/v0.9.0) (2025-02-17)


### Features

* **templates:** add priority class template ([a735e47](https://github.com/jgnagy/metatron/commit/a735e470d0a2f5c7c471ec95a7559cbbe8349268))
* **templates:** add support for pod priority ([f73d7b2](https://github.com/jgnagy/metatron/commit/f73d7b293c26eb0b5e2f65212c87a32b701b2151))

## [0.8.8](https://github.com/jgnagy/metatron/compare/v0.8.2...v0.8.8) (2025-02-16)


### Features

* adding support for LimitRange resource ([b779d47](https://github.com/jgnagy/metatron/commit/b779d4764ccf5b0e687ff328e69808ae12ff3c30))
* adds dataSource and dataSourceRef to PVCs ([5339a4e](https://github.com/jgnagy/metatron/commit/5339a4ea732695530814e281f6d0ae2de3e7889d))
