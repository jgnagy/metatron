# Kubernetes Resource Versioning

- **Status:** proposed design; implementation has not started
- **Issue:** [#30 — Support Kubernetes Resource Versioning](https://github.com/jgnagy/metatron/issues/30)
- **Scope of this change:** documentation only. No code, specs, release files, or
  `CHANGELOG.md` changes are part of this design PR.
- **Chosen direction:** per-kind version registry with parameter capabilities and
  validation, plus a per-instance `api_version:` keyword as sugar. This is the
  third shape: registry plus validation, with the keyword as a selector rather
  than a separate source of truth.

## 1. Summary

Most Metatron templates hardcode one `apiVersion` in their constructor; the rest
inherit the base class's `v1`. For example, `Deployment` sets `apps/v1` and
`HorizontalPodAutoscaler` sets `autoscaling/v2`. A caller can mutate the
`api_version` accessor after construction, but nothing checks that the resulting
manifest is valid for the requested version.

This design makes the version a first-class, per-kind concept:

1. A **version registry** owns the supported versions, the default version, the
   lifecycle status, and the parameters each version accepts, requires, or
   forbids.
2. A per-instance **`api_version:` keyword** selects a registry entry. It is
   sugar over the registry, not a second source of truth.
3. **Validation** runs when the manifest is rendered, so it sees the final
   hash after all attribute assignments. It rejects unknown versions, unknown
   parameters, missing required parameters, wrong types/values, and
   version-specific incompatibilities before a controller sends the manifest to
   Kubernetes.

The rollout is deliberately incremental: the base mechanism and `Deployment`
ship first, then one resource per pull request. Existing constructors, defaults,
and rendered hashes stay unchanged.

## 2. Problem

### 2.1 Current behavior

`Metatron::Template#initialize` sets `@api_version = "v1"`. Subclasses overwrite
it immediately after `super`:

```ruby
def initialize(name)
  super
  @api_version = "autoscaling/v2"
  # ...
end
```

The `api_version` accessor is public, so callers can change it, but there is no
validation. A caller can render `autoscaling/v2beta2` with the exact same hash
shape as `autoscaling/v2`, or render `apps/v1beta1` with fields that only exist
in `apps/v1`. Kubernetes rejects those manifests at apply time, often after a
controller has already done work.

### 2.2 What the issue asks for

The triage comment describes two possible shapes:

> Two reasonable shapes for a fix, when someone picks this up:
>
> 1. **Per-instance override** — accept an `api_version:` keyword on template
>    constructors that defaults to the current hardcoded value. Lowest-friction,
>    backward-compatible.
> 2. **Version registry per resource kind** — a small lookup table mapping
>    `kind → [supported versions]` with a default, so callers can request e.g.
>    `autoscaling/v2beta2` for an HPA without touching every template.
>
> Option 1 is the smaller change and would unblock the common case (a user who
> needs an older `apiVersion` for a cluster that hasn't shipped the GA version
> yet). Option 2 is more work but maps cleanly onto how Kubernetes itself
> versionates resources.

The owner raised the bar beyond a lookup table:

> Beyond merely allowing different values for the `apiVersion`, the intention is
> to make metatron's templates "understand" the different supported parameters
> each version has and validate as much as possible that the rendered template
> will be usable for that version.
>
> Obviously we can't check ever possibility, but improvements on this will make
> metatron's templates more valuable and catch errors early.

### 2.3 Why Option 1 or Option 2 alone is not enough

- **Option 1 alone** is a setter with a better name. It solves the common case
  but cannot answer "is `behavior` legal in `autoscaling/v2beta1`?" or "does
  `Deployment` in `extensions/v1beta1` require a selector?" It does not satisfy
  the owner's validation requirement.
- **Option 2 alone** tells callers which strings are accepted, but not which
  parameters those strings allow. A caller could still render an invalid
  manifest for a "supported" version.
- **Option 3** keeps the registry as the source of truth and adds capabilities
  and validation to each entry. The per-instance keyword becomes a convenient
  selector for a registry entry. This is the chosen direction.

## 3. Goals and non-goals

### Goals

- Make the supported `apiVersion` values for each Kubernetes kind explicit and
  discoverable from Ruby.
- Allow a caller to request an older or newer version per instance without
  changing the template class's default.
- Validate, as far as practical, that a rendered hash is usable for the
  selected version: allowed, required, and forbidden parameters; scalar types
  and ranges; nested hashes and arrays where they matter; cross-field rules.
- Preserve every existing constructor signature, default value, and rendered
  hash for callers that do not opt in to a different version.
- Keep the migration incremental and independently revertible, one resource per
  pull request.
- Avoid new runtime dependencies. Use only the Ruby standard library.

### Non-goals

- A complete Kubernetes OpenAPI schema validator or an admission webhook.
  Metatron validates the parameters its templates expose, not arbitrary
  user-supplied objects.
- Server-side dry-run, API discovery, or automatic negotiation with a live
  cluster.
- Custom resource definition (CRD) versioning for Metatron's own resources.
- Changing any template's current default `apiVersion`.
- Validating every nested pod field in phase 1. Pod/container deep validation
  arrives with the `Pod` and `Container` migrations.
- Warning or failing solely because a version is old. Old versions remain
  renderable when they are registered; lifecycle status is metadata unless a
  caller asks for strict mode.
- Editing `CHANGELOG.md`, `lib/metatron/version.rb`, or
  `.release-please-manifest.json` as part of this design.

## 4. Terminology

| Term | Meaning |
| --- | --- |
| **Kind** | The Kubernetes resource kind, e.g. `Deployment` or `HorizontalPodAutoscaler`. The registry is keyed by kind, not by Ruby class name. |
| **Version definition** | One supported `apiVersion` for a kind, with lifecycle metadata and a parameter schema. |
| **Parameter rule** | A recursive description of one rendered field: type, requiredness, allowed values, bounds, nested properties/items, and optional custom validator. |
| **Construction time** | Inside the template's `initialize`, after `super`. Used for the version choice and for constructor keyword arguments. |
| **Render time** | Inside `Template#render`, after the template has built the final hash. Used for everything that can be changed through accessors. |
| **Legacy/unmigrated template** | A template with no registry entry yet. It keeps its current behavior and is not validated. |

## 5. Architecture

### 5.1 Components

```text
Template subclass (e.g. Deployment)
  │  versioned_resource(default:, versions:) at class definition time
  ▼
Metatron::Versioning::Registry
  │  kind → Kind
  ▼
Kind
  │  default version + versions hash
  ▼
Version
  │  api_version, status, since/removed_in metadata, schema, forbidden, validator
  ▼
ParameterRule tree
  │  type, required, allowed, properties, items, additional_properties, ...
  ▼
Template instance
  │  initialize(name, api_version: nil) resolves a Version
  │  render builds the hash, then validates it against that Version
  ▼
Rendered Hash
```

The registry is the source of truth. The `api_version:` keyword and the
`api_version` accessor only select an entry; they do not define support.

### 5.2 Files to add in phase 1

```text
lib/metatron/versioning.rb                    # requires the files below; global registry
lib/metatron/versioning/errors.rb             # error hierarchy
lib/metatron/versioning/parameter_rule.rb     # recursive parameter rule + validation
lib/metatron/versioning/version.rb            # one apiVersion definition
lib/metatron/versioning/kind.rb               # kind → default + versions
lib/metatron/versioning/registry.rb           # registration and lookup
lib/metatron/versioning/schema_validator.rb   # validates a rendered hash against a rule set
```

`lib/metatron.rb` requires `metatron/versioning` before `metatron/template`.
`lib/metatron/template.rb` gains the base-class API described below.
`lib/metatron/templates/deployment.rb` becomes the first migrated template.

No existing file is renamed. No public constant is removed. The new namespace is
`Metatron::Versioning`.

### 5.3 Data structures

#### `Metatron::Versioning::ParameterRule`

A rule describes one field. It is recursive so it can describe arrays of
objects and nested hashes. The public constructor is keyword-only.

```ruby
module Metatron
  module Versioning
    class ParameterRule
      # type:                  Class, Array<Class>, or nil
      # required:              true if the key must be present and non-nil
      # properties:            Hash<Symbol, ParameterRule> for Hash values
      # items:                 ParameterRule for Array elements
      # additional_properties: false (default; only used with properties), true,
      #                       a Class, or a ParameterRule
      # allowed:               Array of allowed scalar values
      # minimum/maximum:       Numeric bounds
      # min_items:             minimum Array length
      # forbidden:             Hash<Symbol, String> of known-invalid keys and hints
      # validator:             callable(value, resource) → nil/true or String error detail
      def initialize(type: nil, required: false, properties: nil, items: nil,
                     additional_properties: false, allowed: nil, minimum: nil,
                     maximum: nil, min_items: nil, forbidden: {}, validator: nil)
        # ...
      end

      def validate!(value, path:, resource:)
        # raises Metatron::Versioning::ValidationError subclasses
      end
    end
  end
end
```

Rules for `nil`: a non-required rule skips a `nil` value. A required rule raises
`MissingParameterError` for a missing or `nil` value. Some templates `compact`
their hashes; others render `nil` keys (for example, `NetworkPolicy` renders
`spec.podSelector: nil` by default). Both forms are valid: an optional `nil` is
treated as absent, and a schema must not mark a field required merely because
the template emits the key.

Hash rules have two explicit modes:

- **Open by default.** `properties: nil` means "any key is accepted". This is
  what `rule(type: Hash)` means. `additional_properties` may be `true` or a
  `SomeClass`/`ParameterRule` to validate values; `false` is treated like
  `true` because there is no key list to close.
- **Closed when `properties` is present.** `properties: { ... }` with
  `additional_properties: false` rejects any key not listed.
  `additional_properties: true` accepts arbitrary extra keys.
  `additional_properties: SomeClass` or a `ParameterRule` validates the values
  of unknown keys.

This is intentional: bare `rule(type: Hash)` is permissive, so free-form fields
such as `Deployment#strategy`, HPA `behavior`, the phase-1 pod `template`, and
`ResourceQuota.spec` keep accepting the hashes existing callers pass. Use
`properties` when the keys are known. Metadata labels and annotations are
validated separately by the base metadata check and are not part of this rule
tree.

The rule of thumb is: **validate what Metatron can know per version; pass
opaque upstream sub-objects through unchanged.** Unknown-key rejection only
applies where a version-specific nested spec is explicitly modeled (for example,
HPA `metrics` when that migration lands). A bare Hash is not a promise that
Metatron understands every upstream field inside it.

#### `Metatron::Versioning::Version`

```ruby
module Metatron
  module Versioning
    class Version
      attr_reader :api_version, :status, :since, :deprecated_in, :removed_in,
                  :schema, :forbidden, :validator, :notes

      # status: :stable, :beta, :alpha, :deprecated, or :removed
      # schema: Hash<Symbol, ParameterRule> for rendered keys other than
      #         :apiVersion, :kind, and :metadata
      # forbidden: Hash<Symbol, String> for known-invalid root keys and hints
      # validator: callable(resource) → nil/true or String error detail
      def initialize(api_version:, status: :stable, since: nil, deprecated_in: nil,
                     removed_in: nil, schema: {}, forbidden: {}, validator: nil,
                     notes: nil)
        # ...
      end

      def stable?; def beta?; def alpha?; def deprecated?; def removed?
      def rule_at(path)                 # e.g. "spec.replicas" → ParameterRule
      def validate!(kind:, resource:)
    end
  end
end
```

`status: :removed` means "upstream Kubernetes no longer serves this version",
not "Metatron refuses to render it". Old clusters still need old API versions,
which is one of the issue's motivating cases. Removed versions are renderable by
default; `allow_removed: false` is available for callers who want strict
behavior. This is explained again in section 7.

The `schema` covers the kind-specific part of the rendered resource. The base
validator always checks `apiVersion`, `kind`, and `metadata`:

- `resource` must be a `Hash`.
- `resource[:apiVersion]` must equal the selected version string.
- `resource[:kind]` must equal the requested kind.
- `resource[:metadata]` must be a `Hash` with a non-empty String `:name`.
- Optional metadata keys are `:namespace`, `:labels`, and `:annotations`.
  Labels and annotations must be `Hash` values. Phase 1 does not validate
  label/annotation key or value syntax; that keeps Unicode and
  controller-specific values working.
- Unknown metadata keys are rejected.

`Version#rule_at("spec.replicas")` walks `schema` and its `properties` to find
the rule for a constructor parameter. It is a convenience for
`validate_parameter!`; it does not need to understand array indexes in phase 1.
A missing path is a programming error and raises `UnknownParameterError`, while
an unexpected key in a rendered hash raises `UnsupportedParameterError`.

Everything else in the rendered hash is validated against `schema`. This
uniformly handles resources with a `spec` (`Deployment`) and resources whose
versioned fields live at the root (`ConfigMap#data`, `Secret#type`,
`PriorityClass#value`, RBAC `rules`).

#### `Metatron::Versioning::Kind`

```ruby
module Metatron
  module Versioning
    class Kind
      attr_reader :kind, :default, :versions, :allow_removed

      def initialize(kind:, default:, versions:, allow_removed: true)
        # ...
      end

      def version(api_version)          # raises UnknownVersionError
      def default_version               # Version
      def supported_versions            # Array<String>
      def default_api_version           # String
    end
  end
end
```

#### `Metatron::Versioning::Registry`

```ruby
module Metatron
  module Versioning
    class Registry
      def initialize
        @kinds = {}
      end

      # Accepts raw hashes from the DSL, normalizes them into Kind/Version/
      # ParameterRule objects, and stores the result by kind.
      # Re-registering the same kind replaces the previous entry so Rails code
      # reloading does not accumulate duplicate registrations.
      def register(kind:, default:, versions:, allow_removed: true)

      def fetch(kind)                   # raises UnknownKindError
      def registered?(kind)             # Boolean
      def resolve(kind:, api_version:)  # returns a Version; nil means default
      def default_api_version(kind)
      def supported_api_versions(kind)
      def all                           # Hash<String, Kind>, for introspection
    end

    def self.registry
      @registry ||= Registry.new
    end

    def self.rule(**kwargs)
      ParameterRule.new(**kwargs)
    end
  end
end
```

`Registry#resolve` semantics:

1. `api_version` is `nil` → return the kind's default version.
2. `api_version` is not a non-empty String → `InvalidVersionError`.
3. The kind has no entry → `UnknownKindError`.
4. The version is not registered → `UnknownVersionError`, listing supported
   versions.
5. The version is `:removed` and the kind has `allow_removed: false` →
   `RemovedVersionError`.
6. Otherwise return the `Version`.

Registration raises a `RegistryError` if the default is not one of the
registered versions, a version key is not a non-empty String, or a schema rule
is not a `ParameterRule`. The registry is populated while template files load
and is read-only after boot in normal use. Registration replaces an existing
kind with the same name; this is intentional for development reloading and test
isolation, and it is covered by a spec.

### 5.4 Base-class API

`Metatron::Template` gains the following. Bodies are abbreviated; the real
implementation must keep RuboCop's method-length and complexity limits.

```ruby
module Metatron
  class Template
    class << self
      # Called in the class body of a migrated template.
      def versioned_resource(default:, versions:, allow_removed: true)
        Versioning.registry.register(
          kind: template_kind,
          default:,
          versions:,
          allow_removed:
        )
      end

      # Registry lookup, not a class ivar, so subclasses of a migrated
      # template inherit the same kind's version support.
      def versioned? = Versioning.registry.registered?(template_kind)

      # "Deployment", not "Metatron::Templates::Deployment". Subclasses of a
      # template report their nearest Metatron ancestor, matching #kind.
      def template_kind
        nearest_metatron_ancestor.name.split("::").last
      end

      def supported_api_versions
        Versioning.registry.supported_api_versions(template_kind)
      end

      def default_api_version
        Versioning.registry.default_api_version(template_kind)
      end
    end

    # Existing readers/writers remain. Only api_version changes.
    attr_accessor :name, :additional_labels
    attr_writer :base_labels
    attr_reader :api_version, :kind
    alias apiVersion api_version

    def initialize(name, api_version: nil)
      # ... existing name validation ...
      @name = name
      @kind = find_kind
      @additional_labels = {}

      if self.class.versioned?
        @version_definition = Versioning.registry.resolve(kind: @kind, api_version:)
        @api_version = @version_definition.api_version
      elsif api_version
        raise ArgumentError,
              "#{@kind} does not support api_version: overrides yet"
      else
        @api_version = "v1"
      end

      run_initializers
    end

    def api_version=(value)
      if self.class.versioned?
        @version_definition = Versioning.registry.resolve(kind: @kind, api_version: value)
        @api_version = @version_definition.api_version
      else
        # Preserve the existing public accessor for unmigrated templates.
        @api_version = value
      end
    end

    # Public entry point. Migrated templates implement #render_resource.
    def render
      validate_rendered!(render_resource)
    end

    # Validates without requiring the caller to keep the rendered hash.
    # Returns true; raises on failure.
    def validate!
      return true unless self.class.versioned?

      validate_rendered!(render_resource)
      true
    end

    # Used by a template's initialize for constructor keyword arguments, e.g.
    # validate_parameter!(:replicas, replicas, path: "spec.replicas").
    def validate_parameter!(_name, value, path:)
      return if value.nil? || !self.class.versioned?

      @version_definition.rule_at(path).validate!(value, path:, resource: nil)
    end

    private

    # Migrated templates rename their old #render body to #render_resource.
    def render_resource
      raise NotImplementedError, "#{self.class} must implement #render_resource"
    end

    def validate_rendered!(resource)
      return resource unless self.class.versioned?

      @version_definition.validate!(kind: @kind, resource:)
      resource
    end
  end
end
```

Key behavior:

- A migrated template **renames `render` to `render_resource`** and makes it
  private. The base `render` builds one hash, validates it, and returns it.
  Unmigrated templates keep their own `render` method, so their behavior is
  unchanged.
- `api_version=` resolves immediately for migrated templates and resets the
  memoized version definition. Unknown versions fail at assignment, not only at
  render.
- `api_version=` remains permissive for unmigrated templates to preserve the
  existing public accessor. The new `api_version:` constructor keyword is
  rejected until a template is migrated, so callers cannot accidentally get an
  unvalidated override through the new API.
- `validate_parameter!` is optional and intended for constructor keyword
  arguments. It skips `nil`, which is important because many optional
  parameters are assigned later or omitted.
- The base constructor accepts `api_version:` for every template so templates
  without a custom `initialize` (for example `ServiceAccount`) can opt in with
  only a registry entry. Templates with a custom `initialize` must add
  `api_version: nil` to their signature and forward it to `super`.

### 5.5 How a template opts in

A migrated template adds a class-level `versioned_resource` declaration and
forwards the keyword. Minimal example:

```ruby
class Deployment < Template
  versioned_resource(
    default: "apps/v1",
    versions: {
      "apps/v1" => {
        status: :stable,
        since: "1.9",
        schema: { spec: deployment_spec_schema }
      }
    }
  )

  def initialize(name, replicas: 2, api_version: nil)
    super(name, api_version:)
    @replicas = replicas
    validate_parameter!(:replicas, replicas, path: "spec.replicas")
  end

  private

  def render_resource
    # the old #render body
  end
end
```

Templates without a custom `initialize` need no constructor change; they
inherit `Template#initialize(name, api_version: nil)`. Helpers such as route
`Rule`, `Filter`, and `Gateway::Listener` do **not** get registry entries.
They are validated as nested rules in their parent resource's schema, because
they are fragments of a parent resource and do not carry their own
`apiVersion`.

### 5.6 Validation pipeline

| Check | When | Example |
| --- | --- | --- |
| `api_version` is a known version for the kind | Construction and `api_version=` | `Deployment.new("x", api_version: "apps/v9")` raises `UnknownVersionError` |
| Constructor keyword values match their rules | Construction, via `validate_parameter!` | `Deployment.new("x", replicas: "2")` raises `InvalidParameterError` |
| `apiVersion`/`kind` in the rendered hash match the selected version | Render | A partially migrated template that still hardcodes a different version fails |
| `metadata` shape and `name` presence | Render | Missing `metadata.name` raises `MissingParameterError` |
| Required root fields | Render | HPA `spec.maxReplicas` is required |
| Unknown root fields | Render | HPA `spec.behavior` in `autoscaling/v2beta1` raises `UnsupportedParameterError` |
| Forbidden known-legacy fields with hints | Render | HPA `spec.metrics[0].resource.targetAverageUtilization` in `autoscaling/v2` |
| Scalar types, ranges, enums, array lengths | Render | `spec.replicas` must be an Integer >= 0 |
| Nested hashes/arrays | Render | HPA metrics items |
| Cross-field rules | Render | HPA `minReplicas <= maxReplicas` |
| Opaque upstream sub-objects | Render | Bare `rule(type: Hash)` for `Deployment.strategy`, HPA `behavior`, or pod `template` accepts the hash unchanged; unknown keys inside are not rejected because Metatron is not modeling that sub-object for the version yet |
| Custom version validator | Render | Version-specific rule that cannot be expressed declaratively |

Validation is **fail-fast** in phase 1: the first error raises. This keeps the
validator small and the error messages precise. Collecting all errors into one
exception is a possible follow-up, but it is not required for the first
migration.

Everything that can be changed by an accessor is validated at render time.
Instrumenting every setter would touch hundreds of attributes, hurt
performance, and still not solve cross-field rules. `render` is the single
choke point where the complete manifest exists.

### 5.7 Errors

All versioning errors inherit from `Metatron::Versioning::Error`, which inherits
from `ArgumentError`. That matches the existing `Template#initialize` name
validation and lets callers continue to rescue `ArgumentError` where they
already do.

```ruby
module Metatron
  module Versioning
    class Error < ArgumentError; end

    class RegistryError < Error; end
    class UnknownKindError < RegistryError; end
    class UnknownVersionError < RegistryError; end
    class InvalidVersionError < RegistryError; end
    class RemovedVersionError < RegistryError; end

    class ValidationError < Error
      attr_reader :kind, :api_version, :path
    end
    class UnknownParameterError < ValidationError; end
    class UnsupportedParameterError < ValidationError; end
    class MissingParameterError < ValidationError; end
    class InvalidParameterError < ValidationError; end
  end
end
```

Messages name the kind, version, and path, and list alternatives where useful.
They never echo rendered values for `String`, `Hash`, or `Array` parameters,
because secrets and large payloads would leak into logs. Type errors report the
class instead.

```text
unsupported api_version "autoscaling/v9" for kind HorizontalPodAutoscaler;
supported versions: autoscaling/v2beta1, autoscaling/v2beta2, autoscaling/v2

unsupported parameter "spec.behavior" for HorizontalPodAutoscaler
autoscaling/v2beta1; allowed parameters: spec.maxReplicas, spec.metrics,
spec.minReplicas, spec.scaleTargetRef

unsupported parameter "spec.metrics[0].resource.target" for
HorizontalPodAutoscaler autoscaling/v2beta1; use targetAverageUtilization or
targetAverageValue

missing required parameter "spec.maxReplicas" for HorizontalPodAutoscaler
autoscaling/v2

parameter "spec.replicas" for Deployment apps/v1 must be an Integer, got String

parameter "spec.replicas" for Deployment apps/v1 must be >= 0, got -1
```

## 6. Expressing per-version divergence

The registry must be able to say three different things:

- **Allowed:** a key exists in this version's schema.
- **Required:** a key must be present and non-`nil`.
- **Forbidden:** a key is known to be invalid for this version, with a useful
  hint. Unknown keys are also rejected; `forbidden` exists to produce a better
  message for common legacy names.

### 6.1 Deployment: `apps/v1` vs the historical beta versions

`Deployment` is the phase 1 pilot. It is a good mechanism test because it has a
well-understood, stable `apps/v1` shape and a real set of historical versions.
It is not the hardest divergence test; HPA is.

Relevant upstream differences for the fields Metatron renders:

| Field | `apps/v1` | `apps/v1beta2` | `apps/v1beta1` | `extensions/v1beta1` |
| --- | --- | --- | --- | --- |
| `spec.selector` | required | optional, defaulted from template labels | optional, defaulted from template labels | optional, defaulted from template labels |
| `spec.rollbackTo` | removed | existed | existed | existed |

Metatron currently always renders `spec.selector`, never renders
`rollbackTo`, and does not expose `progressDeadlineSeconds` or
`revisionHistoryLimit`. The rendered shape is valid across all four versions.
The registry therefore registers all four and uses the same spec schema,
requiring `selector` in Metatron's output for every version because the
template always emits it. Upstream defaults differ (`progressDeadlineSeconds`,
`revisionHistoryLimit`, `maxSurge`/`maxUnavailable`); they are recorded as
`notes`, not validated, because Metatron cannot know whether a caller wanted
Kubernetes' default or an explicit value.

Phase 1 registration sketch:

```ruby
DEPLOYMENT_SPEC = Metatron::Versioning.rule(
  type: Hash,
  required: true,
  properties: {
    replicas: Metatron::Versioning.rule(type: Integer, minimum: 0),
    strategy: Metatron::Versioning.rule(type: Hash),
    selector: Metatron::Versioning.rule(
      type: Hash,
      required: true,
      properties: {
        matchLabels: Metatron::Versioning.rule(
          type: Hash,
          required: true,
          additional_properties: true
        )
      }
    ),
    template: Metatron::Versioning.rule(type: Hash, required: true)
    # Pod template internals are validated when Pod/Container migrate.
  }
)

class Deployment < Template
  versioned_resource(
    default: "apps/v1",
    versions: {
      "apps/v1" => {
        status: :stable, since: "1.9",
        schema: { spec: DEPLOYMENT_SPEC }
      },
      "apps/v1beta2" => {
        status: :removed, since: "1.8", removed_in: "1.16",
        schema: { spec: DEPLOYMENT_SPEC }
      },
      "apps/v1beta1" => {
        status: :removed, removed_in: "1.16",
        schema: { spec: DEPLOYMENT_SPEC }
      },
      "extensions/v1beta1" => {
        status: :removed, removed_in: "1.16",
        schema: { spec: DEPLOYMENT_SPEC },
        notes: "selector defaults from template labels; maxSurge defaults to 1"
      }
    }
  )
end
```

`strategy` and `template` are bare `type: Hash` rules, so they are permissive
under the open-map semantics in section 5.3. That is deliberate for phase 1:
existing callers pass free-form hashes, and deep pod-template validation arrives
with the `Pod`/`Container` migration.

Construction validates the version choice and the `replicas` constructor
keyword. Render validates everything else: `strategy`, `selector`, `template`,
unknown `spec` keys, and the identity of `apiVersion`/`kind`.

Acceptance for the pilot: the default render is byte-for-byte the same hash as
before; `api_version: "apps/v1beta2"` changes only `apiVersion`; unknown
versions fail; `replicas` type/range errors fail; `strategy` type errors fail;
unknown `spec` keys fail.

### 6.2 HorizontalPodAutoscaler: `v2beta2` vs `v2`, and the real `v2beta1` split

This is the first genuine divergence migration. It is worth being precise about
what changed, because the Kubernetes deprecation guide's wording can mislead.

- **`autoscaling/v2beta1`** uses legacy metric target fields directly on the
  source:
  - `metrics[].resource.targetAverageUtilization` (integer percentage)
  - `metrics[].resource.targetAverageValue` (quantity)
  - no `spec.behavior`
- **`autoscaling/v2beta2`** introduced the `target` object:
  - `metrics[].resource.target.type` (`Utilization`, `Value`, or
    `AverageValue`)
  - `metrics[].resource.target.averageUtilization`,
    `target.averageValue`, or `target.value`
  - `spec.behavior` is available
- **`autoscaling/v2`** is the GA form of the `v2beta2` schema. The metrics
  shape and `behavior` are the same. `v2beta2` is deprecated/removed; `v2` is
  stable.

The Kubernetes deprecation guide's `v2beta2` section says
"`targetAverageUtilization` is replaced with `target.averageUtilization`". That
replacement actually happened in `v2beta2` (from `v2beta1`); `v2beta2` and `v2`
share the `target` schema. Metatron should model the real split:

- Reuse one `HPA_V2_SCHEMA` for `v2beta2` and `v2`.
- Give `v2beta2` status `:removed`, `since: "1.12"`, `removed_in: "1.26"` and
  `v2` status `:stable`, `since: "1.23"`.
- Give `v2beta1` a different metrics schema and forbid `behavior`.

If the owner has a concrete `v2beta2` vs `v2` field difference in mind, it
should be added as an explicit rule; the design does not invent one.

Construction validates only the version choice for HPA; all metric and
cross-field checks happen at render, because callers assign `metrics`,
`min_replicas`, and the rest after construction.

In the snippets below, `rule(...)` is shorthand for
`Metatron::Versioning.rule(...)`.

Abridged schema:

```ruby
HPA_SCALE_TARGET_REF = rule(
  type: Hash,
  required: true,
  properties: {
    apiVersion: rule(type: String, required: true),
    kind: rule(type: String, required: true),
    name: rule(type: String, required: true)
  }
)

HPA_TARGET = rule(
  type: Hash,
  required: true,
  properties: {
    type: rule(type: String, required: true,
               allowed: %w[Utilization Value AverageValue]),
    averageUtilization: rule(type: Integer, minimum: 1),
    averageValue: rule(type: String),
    value: rule(type: String)
  }
)

HPA_V2_METRICS = rule(
  type: Array,
  items: rule(
    type: Hash,
    properties: {
      type: rule(type: String, required: true,
                 allowed: %w[Resource Pods Object External ContainerResource]),
      resource: rule(
        type: Hash,
        properties: {
          name: rule(type: String, required: true),
          target: HPA_TARGET
        },
        forbidden: {
          targetAverageUtilization: "use target.averageUtilization in v2beta2/v2",
          targetAverageValue: "use target.averageValue in v2beta2/v2"
        }
      )
      # pods/object/external/containerResource schemas follow the same pattern
    }
  )
)

HPA_V2_SCHEMA = {
  spec: rule(
    type: Hash,
    required: true,
    properties: {
      scaleTargetRef: HPA_SCALE_TARGET_REF,
      minReplicas: rule(type: Integer, minimum: 0),
      maxReplicas: rule(type: Integer, required: true, minimum: 1),
      metrics: HPA_V2_METRICS,
      behavior: rule(type: Hash)
    }
  )
}

HPA_V2BETA1_SCHEMA = {
  spec: rule(
    type: Hash,
    required: true,
    forbidden: {
      behavior: "behavior is not available in autoscaling/v2beta1"
    },
    properties: {
      scaleTargetRef: HPA_SCALE_TARGET_REF,
      minReplicas: rule(type: Integer, minimum: 0),
      maxReplicas: rule(type: Integer, required: true, minimum: 1),
      metrics: rule(
        type: Array,
        items: rule(
          type: Hash,
          properties: {
            type: rule(type: String, required: true,
                       allowed: %w[Resource Pods Object External ContainerResource]),
            resource: rule(
              type: Hash,
              properties: {
                name: rule(type: String, required: true),
                targetAverageUtilization: rule(type: Integer, minimum: 1),
                targetAverageValue: rule(type: String)
              },
              forbidden: {
                target: "target is autoscaling/v2beta2+; use targetAverageUtilization " \
                        "or targetAverageValue here"
              }
            )
            # pods/object/external/containerResource schemas follow the same pattern
          }
        )
      )
    }
  )
}
```

Cross-field rule for every HPA version:

```ruby
HPA_CROSS_FIELD = lambda do |resource|
  spec = resource[:spec]
  min = spec[:minReplicas]
  max = spec[:maxReplicas]
  "spec.minReplicas (#{min}) must be <= spec.maxReplicas (#{max})" if min && max && min > max
end
```

The real migration should also validate that each metric item has exactly the
source matching its `type` (`resource`, `pods`, `object`, `external`, or
`containerResource`), and that `target` uses the field matching
`target.type` (`averageUtilization` for `Utilization`, `averageValue` for
`AverageValue`, `value` for `Value`). Those are version-level cross-field
validators, not schema shapes. The abridged snippet leaves them out to keep the
divergence readable.

Registration:

```ruby
versioned_resource(
  default: "autoscaling/v2",
  versions: {
    "autoscaling/v2beta1" => {
      status: :removed, since: "1.8", removed_in: "1.25",
      schema: HPA_V2BETA1_SCHEMA, validator: HPA_CROSS_FIELD
    },
    "autoscaling/v2beta2" => {
      status: :removed, since: "1.12", deprecated_in: "1.23", removed_in: "1.26",
      schema: HPA_V2_SCHEMA, validator: HPA_CROSS_FIELD
    },
    "autoscaling/v2" => {
      status: :stable, since: "1.23",
      schema: HPA_V2_SCHEMA, validator: HPA_CROSS_FIELD
    }
  }
)
```

Validation outcomes:

| Rendered input | `v2beta1` | `v2beta2` | `v2` |
| --- | --- | --- | --- |
| `metrics: [{ type: "Resource", resource: { name: "cpu", target: { type: "Utilization", averageUtilization: 80 } } }]` | `UnsupportedParameterError` at `resource.target` | valid | valid |
| `metrics: [{ type: "Resource", resource: { name: "cpu", targetAverageUtilization: 80 } }]` | valid | `UnsupportedParameterError` at `resource.targetAverageUtilization` and missing `target` | same as `v2beta2` |
| `behavior: { scaleDown: { stabilizationWindowSeconds: 300 } }` | `UnsupportedParameterError` at `spec.behavior` | valid (bare Hash pass-through in phase 1; nested validation later) | valid (same) |
| `minReplicas: 10, maxReplicas: 2` | `InvalidParameterError` from the cross-field validator | same | same |
| `metrics: [{ type: "Resource", resource: { name: "cpu", target: { type: "Utilization", averageUtilization: 0 } } }]` | not applicable | `InvalidParameterError` (minimum 1) | same |

`autoscaling/v1` is intentionally **not** registered. The current template
does not expose `targetCPUUtilizationPercentage` and does not render the v1
shape, so registering it would claim support Metatron cannot deliver. Adding v1
would be a separate feature: add the parameter, add a version-aware render
branch, then register it.

### 6.3 Other divergences to plan for

- **Ingress.** `networking.k8s.io/v1` uses `pathType` and
  `backend.service.name` / `backend.service.port`. The beta versions use
  `backend.serviceName` / `backend.servicePort`; `extensions/v1beta1` predates
  `pathType`. Supporting the betas requires a version-aware render branch, not
  just a schema. The default `networking.k8s.io/v1` output must stay unchanged.
- **CronJob.** `timeZone` was added in Kubernetes 1.24 behind the
  `CronJobTimeZone` feature gate and existed in both `batch/v1` and
  `batch/v1beta1` before `v1beta1` was removed in 1.25. The API version alone
  does not say whether the gate is enabled on a 1.24 cluster, so register
  `timeZone` for both versions and record the feature-gate note. Do not forbid
  it for `batch/v1beta1`; that would reject a field that was valid there. This
  makes CronJob a lifecycle-metadata example rather than a field-presence
  divergence.
- **VolumeSnapshot / VolumeSnapshotContent.** `snapshot.storage.k8s.io/v1` and
  `v1beta1` mostly share the fields Metatron renders. The served versions
  depend on the installed external-snapshotter CRDs, not only the Kubernetes
  minor. Register both as renderable, with lifecycle metadata and a note that
  the cluster must serve the requested version.
- **PersistentVolumeClaim.** Currently only `v1`, so this migration is
  validation-only. `dataSource`/`dataSourceRef` are feature-gated fields within
  `v1`; API version alone cannot tell whether a given cluster supports
  `dataSourceRef.namespace`.

## 7. Backward compatibility

The migration is designed so that an application can upgrade Metatron without
changing a single default manifest.

| Guarantee | How it is enforced |
| --- | --- |
| Existing constructor signatures keep working | `api_version:` is a new trailing keyword with a `nil` default. Positional arguments are untouched. |
| Default `apiVersion` is unchanged | Each registry entry's default must equal the template's current hardcoded value. A contract spec asserts the expected map. |
| Default rendered hash is unchanged | Migrated templates keep the same hash construction. `render` returns exactly the same hash for the default version. Existing examples must pass without edits. |
| Unmigrated templates are unaffected | They keep their own `render` method and have no registry entry. No validation runs for them. |
| Existing `api_version` accessor still works | The reader and `apiVersion` alias remain. The writer is permissive for unmigrated templates and resolves/validates for migrated ones. |
| Existing non-version accessors stay | `name=`, `additional_labels=`, `base_labels=`, `kind`, and their readers are unchanged; only `api_version` gains resolution/validation for migrated templates. |
| Existing error handling still works | New errors inherit from `ArgumentError`, matching the existing name validation. |
| No new runtime dependencies | Only the Ruby standard library. No JSON Schema, dry-run, or API-discovery gems. |
| No changes to release files | `CHANGELOG.md`, `lib/metatron/version.rb`, and `.release-please-manifest.json` are not touched by feature PRs; release-please handles versioning. |

One deliberate behavior change for migrated templates: invalid inputs that
previously rendered and failed at `kubectl apply` now raise at `render`. That is
the point of the feature. It is scoped per template and per PR, so it can be
reverted independently if a rule is too strict.

The `api_version:` keyword is rejected on unmigrated templates until their
registry entry exists. That avoids a misleading "supported" override with no
validation. The old `api_version=` accessor remains permissive on unmigrated
templates to avoid breaking existing callers.

## 8. Migration and rollout plan

### 8.1 Phase 1: base mechanism + Deployment

Phase 1 is one pull request. It adds the registry, validation engine, base-class
API, and the `Deployment` registry entry. `Deployment` is the recommended pilot
rather than HPA because:

- It is one of the most-used templates, so the mechanism gets exercised by real
  callers immediately.
- Its `apps/v1` shape is stable and its historical betas are well documented,
  so it proves multi-version selection and lifecycle metadata without requiring
  a version-aware render branch.
- Its existing specs are detailed, making "default output unchanged" a strong
  regression check.
- HPA is the better **divergence** pilot, but it depends on nested array/hash
  validation. Phase 1 should prove the engine with unit tests using an
  HPA-shaped fixture, then HPA becomes the first divergent migration. This
  avoids blocking the whole registry on the hardest schema.

Phase 1 file changes:

| File | Change |
| --- | --- |
| `lib/metatron/versioning.rb` and `lib/metatron/versioning/*.rb` | New registry, version, rule, validator, and error classes. |
| `lib/metatron.rb` | Require versioning before templates. |
| `lib/metatron/template.rb` | Add `versioned_resource`, version resolution, `render`/`render_resource`, `validate!`, `validate_parameter!`, writer. |
| `lib/metatron/templates/deployment.rb` | Add `versioned_resource`; accept `api_version:`; remove hardcoded assignment; rename `render` to private `render_resource`; validate `replicas` in the constructor. |
| `spec/metatron/versioning/*_spec.rb` | New unit specs for registry, rules, validation, and errors. |
| `spec/metatron/versioning/coverage_spec.rb` | Every `Template` subclass is either registered or in a `PENDING_VERSIONING` allowlist with a reason. |
| `spec/metatron/templates/deployment_spec.rb` | Existing examples unchanged; add default/override/failure examples. |
| `docs/design/resource-versioning.md` | This document. |

Phase 1 acceptance criteria:

- [ ] `Deployment.new("test")` resolves `apps/v1`; `render` equals the previous
      hash exactly.
- [ ] `Deployment.new("test", api_version: "apps/v1beta2")` renders
      `apiVersion: "apps/v1beta2"` and otherwise the same hash.
- [ ] `Deployment.new("test", api_version: "apps/v9")` raises
      `Metatron::Versioning::UnknownVersionError` naming the supported versions.
- [ ] `Deployment.new("test", replicas: "two")` raises
      `InvalidParameterError` at construction.
- [ ] `deployment.replicas = -1; deployment.render` raises
      `InvalidParameterError`.
- [ ] `deployment.strategy = "bad"; deployment.render` raises
      `InvalidParameterError`.
- [ ] An unknown `spec` key raises `UnsupportedParameterError` (tested with a
      fake subclass or by validating directly).
- [ ] `deployment.api_version = "apps/v1beta1"` succeeds; then
      `= "bogus"` raises and leaves the previous version selected.
- [ ] `validate!` returns true for valid output and raises for invalid output.
- [ ] The coverage spec fails if a template is neither registered nor
      allowlisted.
- [ ] `bundle exec rake` (spec, RuboCop, YARD) is green via asdf. The repo pins
      Ruby 4.0.9 in `.ruby-version`; this design was verified on 4.0.10.
- [ ] No changes to `CHANGELOG.md`, `lib/metatron/version.rb`, or
      `.release-please-manifest.json`.

### 8.2 Definition of done for every later migration PR

Every template PR, including phase 1, must satisfy this checklist. For the
rollout tables in section 8.3, the row's "Acceptance focus" plus this checklist
are the acceptance criteria for that step; the corresponding per-template specs
in section 9 are required evidence.

1. The registry entry's default equals the template's current hardcoded
   version (or `"v1"` when it relied on the base default).
2. The constructor accepts `api_version:` and forwards it; the hardcoded
   `@api_version = ...` assignment is removed.
3. The old `render` body becomes private `render_resource`; the public
   `render` is inherited from `Template`.
4. Existing examples pass without changing their expected hashes.
5. New examples cover: default version, every registered version, unknown
   version, unknown/invalid parameter, and any version-specific required or
   forbidden field.
6. The registry coverage allowlist is updated.
7. `bundle exec rake` is green; no new runtime dependencies; no release files
   touched.
8. Public API has YARD comments; new code is RuboCop-clean.

### 8.3 Ordered rollout: the remaining 38 template types

The audit below counts 39 versioned template types in the current tree: 31
resource templates (`Template` subclasses) plus 8 nested schema helpers (five
route `Rule` classes, two route `Filter` classes, and `Gateway::Listener`).
`Container` and `LimitRange::Limit` are value objects that are not `Template`
subclasses and do not carry an `apiVersion`; they are validated through their
parents. `Deployment` is phase 1, leaving 38 types.

Helper rows are listed for completeness but ship in the same PR as their parent
resource. A helper never gets its own registry entry; its schema lives inside the
parent's version definition.

#### Tier 1 — stable single-version resources, lowest risk (PRs 2–19)

Register only the version the template currently renders. Historical betas can
be added later when a caller needs them; that keeps these PRs small and makes
false positives easy to isolate.

| # | Template | Registered version(s) | PR | Acceptance focus |
| --- | --- | --- | --- | --- |
| 1 | `ConfigMap` | `v1` | 2 | Root `data` (Hash) and `immutable` (boolean); no `spec`; default hash unchanged. |
| 2 | `Secret` | `v1` | 3 | Root `type` and `data`; `string_data` is base64-encoded into `data`, so there is no rendered `stringData` key. Error messages never echo values. |
| 3 | `Namespace` | `v1` | 4 | Metadata-only resource; base metadata validation; no `spec`. |
| 4 | `ServiceAccount` | `v1` | 5 | Root `automountServiceAccountToken`; inherited constructor accepts the keyword. |
| 5 | `Service` | `v1` | 6 | Spec `type`, `selector`, `ports`, `clusterIP`, `publishNotReadyAddresses`; optional ports. |
| 6 | `Pod` | `v1` | 7 | Spec produced by `PodProducer`; top-level `spec`, `containers`/`initContainers`, `volumes`, and related keys. Include the `Container` value-object schema in this PR. |
| 7 | `LimitRange` | `v1` | 8 | `spec.limits` array of `Limit` hashes; each item's `type` required. Include the `Limit` value-object schema in this PR. |
| 8 | `ResourceQuota` | `v1` | 9 | `spec` is a free-form Hash; use a bare `rule(type: Hash)` (open map) rather than inventing a quota schema. Optional `spec`. |
| 9 | `NetworkPolicy` | `networking.k8s.io/v1` | 10 | `spec.podSelector` optional and nullable (nil is valid and rendered by default; upstream defaults it to an empty selector); validate it as a Hash only when present. No nil-compaction change is needed. `ingress`/`egress` arrays optional. |
| 10 | `PriorityClass` | `scheduling.k8s.io/v1` | 11 | Root `description`, `globalDefault`, `value`; `value` integer. |
| 11 | `Role` | `rbac.authorization.k8s.io/v1` | 12 | Root `rules` array of policy-rule hashes. |
| 12 | `RoleBinding` | `rbac.authorization.k8s.io/v1` | 13 | Root `roleRef` and `subjects`; `roleRef` required. |
| 13 | `ClusterRole` | `rbac.authorization.k8s.io/v1` | 14 | Root `rules` and optional `aggregationRule`. |
| 14 | `ClusterRoleBinding` | `rbac.authorization.k8s.io/v1` | 15 | Root `roleRef` and `subjects`. |
| 15 | `ReplicaSet` | `apps/v1` | 16 | Spec `replicas`, `selector`, `template`; defaults unchanged. |
| 16 | `DaemonSet` | `apps/v1` | 17 | Spec `selector`, `template`; the unused `replicas` accessor is not rendered and not validated. |
| 17 | `StatefulSet` | `apps/v1` | 18 | Spec `replicas`, `serviceName`, `updateStrategy`, `selector`, `template`, `volumeClaimTemplates`. |
| 18 | `Job` | `batch/v1` | 19 | Spec `suspend`, `backoffLimit`, `activeDeadlineSeconds`, `completions`, `parallelism`, `podFailurePolicy`, `ttlSecondsAfterFinished`, `template`. |

#### Tier 2 — multi-version or genuinely divergent resources (PRs 20–25)

| # | Template | Registered version(s) | PR | Acceptance focus |
| --- | --- | --- | --- | --- |
| 19 | `HorizontalPodAutoscaler` | `autoscaling/v2beta1`, `autoscaling/v2beta2`, `autoscaling/v2` | 20 | Nested metrics schema; `behavior` only in v2beta2/v2; `target` vs `targetAverage*`; min/max cross-field; v2beta2 and v2 reuse one schema; no v1. |
| 20 | `Ingress` | `networking.k8s.io/v1`, `networking.k8s.io/v1beta1`, `extensions/v1beta1` | 21 | Version-aware render branch: `pathType` + `backend.service` for v1; `serviceName`/`servicePort` for betas; v1 default output byte-identical; ingress class annotation behavior tested. |
| 21 | `CronJob` | `batch/v1`, `batch/v1beta1` | 22 | Shared schema; `timeZone` is allowed in both and is feature-gate dependent on 1.24; record the note instead of forbidding it for v1beta1. v1 default unchanged. |
| 22 | `PersistentVolumeClaim` | `v1` | 23 | `dataSource`/`dataSourceRef` shape validation; `storage`/`accessModes`/`storageClassName`; note that `dataSourceRef.namespace` is cluster-version dependent, not apiVersion dependent. |
| 23 | `VolumeSnapshot` | `snapshot.storage.k8s.io/v1`, `snapshot.storage.k8s.io/v1beta1` | 24 | `source` Hash/Content/PVC forms; `volumeSnapshotClassName`; lifecycle metadata; note CRD availability. |
| 24 | `VolumeSnapshotContent` | `snapshot.storage.k8s.io/v1`, `snapshot.storage.k8s.io/v1beta1` | 25 | `driver`, `source`, `deletionPolicy`, `volumeSnapshotRef`, `sourceVolumeMode`; both versions share the render shape. |

#### Tier 3 — Gateway API, version sets depend on installed CRDs (PRs 26–31)

Gateway API resources are grouped last because the served versions depend on the
installed Gateway API CRDs, not only the Kubernetes minor. Each parent PR owns
its nested helpers. `parentRefs` is optional in the Gateway API and in
Metatron's render (the concern emits nothing when the list is empty), so do not
mark it required; a route with no parent refs is a valid manifest even though it
attaches to nothing. Gateway `listeners` is required by the API, but the
template renders an empty array by default; validate its type and presence
without adding a `min_items` rule in phase 1.

| # | Template | Registered version(s) | PR | Acceptance focus |
| --- | --- | --- | --- | --- |
| 25 | `Gateway` | `gateway.networking.k8s.io/v1`, `v1beta1`, `v1alpha2` | 26 | `gatewayClassName`, `listeners` required; listener schema below. |
| 26 | `Gateway::Listener` | inherited from `Gateway` | 26 | Nested schema: `name`, `port`, `protocol` required; `hostname`, `tls`, `allowedRoutes` optional. No own registry entry. |
| 27 | `GRPCRoute` | `gateway.networking.k8s.io/v1`, `v1alpha2` | 27 | `parentRefs` optional, `hostnames`, `rules`; v1 default unchanged. |
| 28 | `GRPCRoute::Rule` | inherited from `GRPCRoute` | 27 | `backendRefs` required; `matches`, `filters` optional. |
| 29 | `GRPCRoute::Filter` | inherited from `GRPCRoute` | 27 | `type` required; config fields version-checked where they differ. |
| 30 | `HTTPRoute` | `gateway.networking.k8s.io/v1`, `v1beta1`, `v1alpha2` | 28 | `parentRefs` optional, `hostnames`, `rules`; v1 default unchanged. |
| 31 | `HTTPRoute::Rule` | inherited from `HTTPRoute` | 28 | `backendRefs`, `matches`, `filters`; path/header/query match shapes. |
| 32 | `HTTPRoute::Filter` | inherited from `HTTPRoute` | 28 | `type` required; request/response header and redirect filters. |
| 33 | `TLSRoute` | `gateway.networking.k8s.io/v1`, `v1alpha2` | 29 | `parentRefs` optional, `hostnames`, `rules`; verify the target Gateway API CRD actually serves both. |
| 34 | `TLSRoute::Rule` | inherited from `TLSRoute` | 29 | `backendRefs` required. |
| 35 | `TCPRoute` | `gateway.networking.k8s.io/v1alpha2` | 30 | Experimental API only; `parentRefs` optional, `rules`; no speculative v1 registration. |
| 36 | `TCPRoute::Rule` | inherited from `TCPRoute` | 30 | `backendRefs` required. |
| 37 | `UDPRoute` | `gateway.networking.k8s.io/v1alpha2` | 31 | Experimental API only; `parentRefs` optional, `rules`. |
| 38 | `UDPRoute::Rule` | inherited from `UDPRoute` | 31 | `backendRefs` required. |

Total after phase 1: 30 resource PRs for 38 template types. Each PR is
independent; reviewers can merge them in any order within a tier, but the order
above keeps the risk ramp deliberate.

### 8.4 Rollout notes

- **One resource per PR.** Do not bundle two resource kinds to save time; the
  whole point is independent review and revert.
- **Default first.** The first example in every spec is the current default
  render. If that example changes, the PR is wrong.
- **No global feature flag.** Defaults are unchanged, so a flag is unnecessary.
  Validation applies only to migrated templates.
- **Release notes.** Use conventional commits (`feat: add version registry for
  Kubernetes resources`, `feat: support Deployment api versions`). Release
  Please will produce the changelog; do not edit it by hand.
- **Rollback.** Revert the offending template PR; the base registry can stay.
  Revert phase 1 only if the base mechanism itself is wrong.

## 9. Test strategy

### 9.1 Unit tests for the registry and validator

New specs under `spec/metatron/versioning/`:

- `registry_spec.rb`
  - registers a kind and returns it by name;
  - resolves `nil` to the default;
  - resolves an explicit version;
  - raises `UnknownKindError` for an unregistered kind;
  - raises `UnknownVersionError` and lists supported versions for an unknown
    string;
  - raises `InvalidVersionError` for non-String/empty input;
  - exposes `supported_api_versions` and `default_api_version`;
  - replaces a re-registered kind (reloading behavior);
  - honors `allow_removed`.
- `parameter_rule_spec.rb`
  - type checks for scalar, Hash, and Array;
  - required vs optional and `nil` handling;
  - minimum/maximum and `min_items`;
  - allowed scalar values;
  - nested `properties` and unknown keys;
  - `additional_properties: true` / `Class` / `ParameterRule`;
  - `items` for arrays and error paths like `items[1].name`;
  - `forbidden` hints;
  - custom validator returning a String vs nil.
- `version_spec.rb`
  - `apiVersion`/`kind` identity checks;
  - metadata name required, optional namespace/labels/annotations;
  - unknown root keys;
  - required root keys;
  - lifecycle predicates (`stable?`, `removed?`, etc.);
  - cross-field validator.
- `coverage_spec.rb`
  - every `Metatron::Template` subclass is either registered in
    `Metatron::Versioning.registry` or listed in `PENDING_VERSIONING` with a
    reason. Removing a template from the allowlist without registering it fails
    the suite.

Use a fresh `Metatron::Versioning::Registry.new` in unit tests so the global
registry is not mutated. Use `stub_const` only when a test needs the global.

### 9.2 Per-template tests

For every migrated template, add a context to its existing spec:

```ruby
describe "api versioning" do
  it "defaults to the current api version" do
    expect(described_class.new("test").api_version).to eq("apps/v1")
  end

  it "accepts an explicit supported version" do
    expect(described_class.new("test", api_version: "apps/v1beta2").render[:apiVersion])
      .to eq("apps/v1beta2")
  end

  it "rejects an unknown version" do
    expect { described_class.new("test", api_version: "apps/v9") }
      .to raise_error(Metatron::Versioning::UnknownVersionError, /apps\/v1/)
  end
end
```

Keep the existing render examples untouched. Add failure examples for the
version-specific rules, e.g.:

```ruby
it "rejects a string replica count" do
  deployment = described_class.new("test")
  deployment.replicas = "two"
  expect { deployment.render }
    .to raise_error(Metatron::Versioning::InvalidParameterError, /Integer/)
end

it "rejects behavior on autoscaling/v2beta1" do
  hpa = described_class.new("test", api_version: "autoscaling/v2beta1")
  hpa.behavior = { scaleDown: { stabilizationWindowSeconds: 300 } }
  expect { hpa.render }
    .to raise_error(Metatron::Versioning::UnsupportedParameterError, /behavior/)
end
```

### 9.3 Regression and contract tests

- **Default version contract:** a spec hardcodes the expected default per kind
  and asserts `default_api_version` for every registered kind. This catches an
  accidental default change during migration.
- **Default render regression:** existing per-template examples are the
  contract. They must pass without edits after `render` becomes the validated
  wrapper.
- **No unvalidated overrides:** for every migrated template, passing an
  unknown `api_version:` must raise. For unmigrated templates, passing the new
  keyword must raise a clear `ArgumentError` until they are migrated.
- **Secret redaction:** a Secret with a sentinel value that fails validation
  must not include the sentinel in the exception message.
- **Helpful paths:** assert that nested errors include the full path, e.g.
  `spec.metrics[0].resource.target`.

### 9.4 Commands

Use asdf (never mise). The repository pins Ruby 4.0.9 in `.ruby-version`; this
design was verified on 4.0.10, which is also green. Select the installed 4.0.x
asdf toolchain you intend to test:

```sh
asdf current ruby   # repo pin is 4.0.9; the verification run used 4.0.10
ruby -v
bundle check
bundle exec rspec spec/metatron/versioning spec/metatron/templates/deployment_spec.rb
bundle exec rake
```

`bundle exec rake` runs the unit suite, RuboCop, and YARD. The integration suite
(`bundle exec rake integration`) needs Docker, k3d, and kubectl; versioning
changes are unit-testable and do not require a cluster. A future optional smoke
test could apply a rendered `Deployment` to the integration cluster, but it is
not part of the per-PR definition of done.

## 10. Risks and open questions

### 10.1 Risks

| Risk | Mitigation |
| --- | --- |
| Strict validation rejects previously accepted but technically invalid manifests. | Per-template rollout; defaults unchanged; rules only cover fields the template actually renders; free-form maps stay permissive; each rule has a failing example and can be relaxed in a follow-up. |
| API version is not the same as cluster version. Fields can be added within a version (`PVC.dataSourceRef.namespace`, `CronJob.timeZone`). | Metadata (`since`, `removed_in`) is informational. Phase 1 does not accept a `kubernetes_version:` option; validation is keyed only by `api_version`. This is an explicit open question below. |
| Removed upstream versions are still needed for old clusters. | `:removed` is metadata, not a rejection. `allow_removed: false` is available for strict callers. |
| HPA nested schema is the hardest case and could expand phase 2. | Phase 1 implements and unit-tests recursive rules with an HPA-shaped fixture; HPA is the first divergent migration, after the stable tier. |
| Gateway API CRD versions drift and vary by installation. | Register only versions verified against the target CRDs; document that the cluster must serve the requested version; do not speculatively register v1 for TCP/UDP. |
| Ingress version-aware rendering could change the default output. | Keep the `networking.k8s.io/v1` branch byte-identical; test the default hash first; branch only for beta versions. |
| Secret values leak into error messages. | Never echo String/Hash/Array values; report the class and path only; add a sentinel-value spec. |
| A subclass overrides `render` instead of `render_resource`, bypassing validation. | Document the `render_resource` contract; the coverage/contract specs guard the built-in templates, and code review covers third-party subclasses. |
| Rails code reloading re-registers classes. | `Registry#register` replaces an existing kind with the same name; covered by a spec. Registration remains a boot-time activity. |
| Duplicate or conflicting kind declarations. | Replacement is intentional for reloading. A future stricter mode can raise on conflicting definitions; it is not needed for phase 1. |
| Validation cost on every render. | One registry lookup per construction and a linear walk of the rendered hash. No impact on unmigrated templates. Controllers render small objects; this is not a hot path. |

### 10.2 Explicit decisions for the owner

Each item is a real product/API decision. The recommendation is what this design
assumes; please confirm or override before phase 1 merges.

| # | Question | Recommendation |
| --- | --- | --- |
| 1 | Should registry declarations live next to each template (`versioned_resource` in the class) or in one central table? | Per-template. It keeps version knowledge next to the render code, makes one-resource-per-PR atomic, and avoids merge conflicts in a large central file. The runtime registry is still the single source of truth. |
| 2 | Should versions marked `:removed` upstream still render? | Yes, by default. Old clusters are a motivating case. Expose `allow_removed: false` for callers who want strict behavior. |
| 3 | Is validation enabled by default for migrated templates? | Yes. A template that cannot validate its own output is not migrated. Invalid inputs now fail earlier, which is the feature. |
| 4 | Should deprecated/removed versions emit a warning? | No automatic warnings. Library logging is noisy and hard to control. Expose `version.status` / `deprecated?` / `removed?` for callers and docs. |
| 5 | Should Metatron accept a `kubernetes_version:` option to validate fields added within an API version? | Not in phase 1. It adds a second dimension to every registry entry and requires a target-cluster decision. Keep `since` metadata informational for now. |
| 6 | `autoscaling/v2beta2` vs `v2`: is there a field-level metrics difference we must model? | No, according to the Kubernetes `k8s.io/api` types: both use `resource.target` and `behavior`. The real schema split is `v2beta1` vs `v2beta2`/`v2`. If you have a concrete counterexample, provide it and we will add an explicit rule. |
| 7 | Should Ingress support the beta versions in its first migration, or only `networking.k8s.io/v1`? | Support all three in one PR with a version-aware render branch, because the backend shape genuinely differs. If scope is a concern, ship v1 only and add betas in a follow-up; do not register a version the template cannot render. |
| 8 | Which Gateway API versions should be registered? | Gateway/HTTPRoute: `v1`, `v1beta1`, `v1alpha2`; GRPCRoute/TLSRoute: `v1`, `v1alpha2`; TCP/UDP: `v1alpha2` only. Verify against the Gateway API CRDs you intend to support before merging. |
| 9 | How strict should free-form fields be (`ResourceQuota.spec`, `labels`, `annotations`, `strategy`, pod `template`)? | Permissive in the first pass: top-level type checks, open `rule(type: Hash)` maps (or `additional_properties: true` inside a closed schema), and deeper schemas only where the template exposes structured fields. Tighten later with evidence. |
| 10 | Should errors inherit from `ArgumentError` or a standalone `StandardError`? | `ArgumentError`, matching the existing name validation and preserving common rescue patterns. |
| 11 | Should cross-field checks such as `selector` matching `template.metadata.labels` be included? | Add them with the workload migrations (Deployment/ReplicaSet/DaemonSet/StatefulSet) as version-level validators, but only after confirming they do not reject manifests Metatron currently produces. This is a genuine correctness win but a behavior change. |
| 12 | Should `validate!` be public? | Yes, it is useful in tests and in callers that want to check before storing a template. `render` uses the same path. |
| 13 | Should the base `render` validate for every migrated template, or should callers opt in to `render!`? | Validate by default in `render`. A separate unvalidated path would undermine the feature and double the public API. |
| 14 | What should happen to `api_version=` on an unmigrated template? | Keep it permissive for backward compatibility, but reject the new `api_version:` constructor keyword until the registry entry exists. This avoids a new unvalidated API while preserving old behavior. |
| 15 | Is the version metadata (`since`, `removed_in`) required for every entry? | No. Use it where it is confidently known. It is documentation/introspection, not enforcement. Unknown dates should be omitted rather than guessed. |

## 11. Appendix: current version audit

The table lists the current default and the versions Metatron could reasonably
support later. "Historical" means upstream no longer serves the version in
current Kubernetes, but old clusters may still need it. Do not register a
version the template cannot render correctly.

| Kind | Current default | Historical / additional versions to consider |
| --- | --- | --- |
| `ClusterRole` | `rbac.authorization.k8s.io/v1` | `v1beta1`, `v1alpha1` (only if a caller needs them) |
| `ClusterRoleBinding` | `rbac.authorization.k8s.io/v1` | `v1beta1`, `v1alpha1` |
| `ConfigMap` | `v1` | none |
| `CronJob` | `batch/v1` | `batch/v1beta1` |
| `DaemonSet` | `apps/v1` | `apps/v1beta2`, `extensions/v1beta1` |
| `Deployment` | `apps/v1` | `apps/v1beta2`, `apps/v1beta1`, `extensions/v1beta1` |
| `Gateway` | `gateway.networking.k8s.io/v1` | `v1beta1`, `v1alpha2` |
| `GRPCRoute` | `gateway.networking.k8s.io/v1` | `v1alpha2` |
| `HorizontalPodAutoscaler` | `autoscaling/v2` | `autoscaling/v2beta2`, `autoscaling/v2beta1`; not `v1` until the template exposes v1 fields |
| `HTTPRoute` | `gateway.networking.k8s.io/v1` | `v1beta1`, `v1alpha2` |
| `Ingress` | `networking.k8s.io/v1` | `networking.k8s.io/v1beta1`, `extensions/v1beta1` |
| `Job` | `batch/v1` | none for the fields Metatron renders |
| `LimitRange` | `v1` | none |
| `Namespace` | `v1` | none |
| `NetworkPolicy` | `networking.k8s.io/v1` | `extensions/v1beta1` (if a caller needs it) |
| `PersistentVolumeClaim` | `v1` | none |
| `Pod` | `v1` | none |
| `PriorityClass` | `scheduling.k8s.io/v1` | `v1beta1`, `v1alpha1` |
| `ReplicaSet` | `apps/v1` | `apps/v1beta2`, `extensions/v1beta1` |
| `ResourceQuota` | `v1` | none |
| `Role` | `rbac.authorization.k8s.io/v1` | `v1beta1`, `v1alpha1` |
| `RoleBinding` | `rbac.authorization.k8s.io/v1` | `v1beta1`, `v1alpha1` |
| `Secret` | `v1` | none |
| `Service` | `v1` | none |
| `ServiceAccount` | `v1` | none |
| `StatefulSet` | `apps/v1` | `apps/v1beta2`, `apps/v1beta1` |
| `TCPRoute` | `gateway.networking.k8s.io/v1alpha2` | none; experimental API |
| `TLSRoute` | `gateway.networking.k8s.io/v1` | `v1alpha2` |
| `UDPRoute` | `gateway.networking.k8s.io/v1alpha2` | none; experimental API |
| `VolumeSnapshot` | `snapshot.storage.k8s.io/v1` | `v1beta1` |
| `VolumeSnapshotContent` | `snapshot.storage.k8s.io/v1` | `v1beta1` |

Nested schema helpers (no own registry entry): `Gateway::Listener`,
`GRPCRoute::Rule`, `GRPCRoute::Filter`, `HTTPRoute::Rule`, `HTTPRoute::Filter`,
`TCPRoute::Rule`, `TLSRoute::Rule`, `UDPRoute::Rule`.

Value objects validated through their parents: `Container`,
`LimitRange::Limit`.
