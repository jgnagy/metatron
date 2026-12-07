# frozen_string_literal: true

require "metatron"

RSpec.describe Metatron::Versioning::Registry do
  let(:registry) { described_class.new }

  def register_test_kind(reg, allow_removed: true)
    reg.register(
      kind: "TestKind",
      default: "v1",
      versions: {
        "v1" => {
          status: :stable,
          schema: { spec: Metatron::Versioning.rule(type: Hash) }
        },
        "v1beta1" => {
          status: :removed,
          schema: { spec: Metatron::Versioning.rule(type: Hash) }
        }
      },
      allow_removed:
    )
  end

  describe "#register" do
    it "registers a kind and returns it" do
      kind = register_test_kind(registry)
      expect(kind.kind).to eq("TestKind")
    end

    it "marks the kind as registered" do
      register_test_kind(registry)
      expect(registry.registered?("TestKind")).to be(true)
    end

    it "replaces a previously registered kind" do
      register_test_kind(registry)
      registry.register(
        kind: "TestKind",
        default: "v1",
        versions: { "v1" => { status: :stable, schema: {} } }
      )
      expect(registry.fetch("TestKind").supported_versions).to eq(["v1"])
    end

    it "rejects a default that is not a registered version" do
      expect do
        registry.register(
          kind: "TestKind",
          default: "v9",
          versions: { "v1" => { status: :stable } }
        )
      end.to raise_error(Metatron::Versioning::RegistryError, /default version/)
    end

    it "rejects a non-String version key" do
      expect do
        registry.register(
          kind: "TestKind",
          default: "v1",
          versions: { 1 => { status: :stable } }
        )
      end.to raise_error(Metatron::Versioning::RegistryError, /non-empty String/)
    end

    it "rejects a schema rule that is not a ParameterRule" do
      expect do
        registry.register(
          kind: "TestKind",
          default: "v1",
          versions: { "v1" => { status: :stable, schema: { spec: "not a rule" } } }
        )
      end.to raise_error(Metatron::Versioning::RegistryError, /ParameterRule/)
    end

    it "rejects a definition hash that sets api_version" do
      expect do
        registry.register(
          kind: "TestKind",
          default: "v1",
          versions: { "v1" => { api_version: "apps/v1", status: :stable } }
        )
      end.to raise_error(Metatron::Versioning::RegistryError, /must not set api_version/)
    end

    it "rejects a Version whose api_version does not match the registry key" do
      expect do
        registry.register(
          kind: "TestKind",
          default: "v1",
          versions: { "v1" => Metatron::Versioning::Version.new(api_version: "v9") }
        )
      end.to raise_error(Metatron::Versioning::RegistryError, /must match the registry key/)
    end

    it "rejects a non-String kind" do
      expect do
        registry.register(
          kind: 42,
          default: "v1",
          versions: { "v1" => { status: :stable } }
        )
      end.to raise_error(Metatron::Versioning::RegistryError, /non-empty String/)
    end
  end

  describe "#fetch" do
    it "returns the kind for a registered kind" do
      register_test_kind(registry)
      expect(registry.fetch("TestKind").default_api_version).to eq("v1")
    end

    it "raises UnknownKindError for an unregistered kind" do
      expect { registry.fetch("Nope") }
        .to raise_error(Metatron::Versioning::UnknownKindError, /unknown kind "Nope"/)
    end
  end

  describe "#resolve" do
    it "resolves nil to the default version" do
      register_test_kind(registry)
      expect(registry.resolve(kind: "TestKind").api_version).to eq("v1")
    end

    it "resolves an explicit version" do
      register_test_kind(registry)
      expect(registry.resolve(kind: "TestKind",
                              api_version: "v1beta1").api_version).to eq("v1beta1")
    end

    it "raises InvalidVersionError for a non-String api_version" do
      register_test_kind(registry)
      expect { registry.resolve(kind: "TestKind", api_version: 42) }
        .to raise_error(Metatron::Versioning::InvalidVersionError, /non-empty String/)
    end

    it "raises InvalidVersionError for an empty api_version" do
      register_test_kind(registry)
      expect { registry.resolve(kind: "TestKind", api_version: "  ") }
        .to raise_error(Metatron::Versioning::InvalidVersionError, /non-empty String/)
    end

    it "raises UnknownVersionError listing supported versions" do
      register_test_kind(registry)
      expect { registry.resolve(kind: "TestKind", api_version: "v9") }
        .to raise_error(Metatron::Versioning::UnknownVersionError, /v1, v1beta1/)
    end

    it "raises UnknownKindError for an unregistered kind" do
      expect { registry.resolve(kind: "Nope") }
        .to raise_error(Metatron::Versioning::UnknownKindError)
    end

    it "renders removed versions by default" do
      register_test_kind(registry)
      expect(registry.resolve(kind: "TestKind", api_version: "v1beta1").removed?).to be(true)
    end

    it "rejects removed versions when allow_removed is false" do
      register_test_kind(registry, allow_removed: false)
      expect { registry.resolve(kind: "TestKind", api_version: "v1beta1") }
        .to raise_error(Metatron::Versioning::RemovedVersionError, /allow_removed/)
    end
  end

  describe "#default_api_version and #supported_api_versions" do
    it "exposes the default version" do
      register_test_kind(registry)
      expect(registry.default_api_version("TestKind")).to eq("v1")
    end

    it "exposes the supported list" do
      register_test_kind(registry)
      expect(registry.supported_api_versions("TestKind")).to eq(%w[v1 v1beta1])
    end
  end

  describe "#all" do
    it "returns a copy of the registered kinds" do
      register_test_kind(registry)
      expect(registry.all.keys).to eq(["TestKind"])
    end

    it "returns a fresh copy on each call" do
      register_test_kind(registry)
      first = registry.all
      second = registry.all
      expect(first).not_to be(second)
    end
  end

  describe "global registry" do
    it "is a single shared instance" do
      first = Metatron::Versioning.registry
      second = Metatron::Versioning.registry
      expect(first).to be(second)
    end
  end
end
