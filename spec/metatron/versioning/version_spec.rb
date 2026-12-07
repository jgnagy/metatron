# frozen_string_literal: true

require "metatron"

RSpec.describe Metatron::Versioning::Version do
  def build_version(**overrides)
    described_class.new(
      api_version: "v1",
      status: :stable,
      schema: {
        spec: Metatron::Versioning.rule(
          type: Hash,
          required: true,
          properties: {
            replicas: Metatron::Versioning.rule(type: Integer, minimum: 0),
            strategy: Metatron::Versioning.rule(type: Hash)
          }
        )
      },
      **overrides
    )
  end

  def valid_resource
    {
      apiVersion: "v1",
      kind: "TestKind",
      metadata: { name: "test" },
      spec: { replicas: 2 }
    }
  end

  describe "#initialize" do
    it "rejects an invalid status" do
      expect { build_version(status: :bogus) }
        .to raise_error(Metatron::Versioning::RegistryError, /invalid status/)
    end

    it "rejects a nil status" do
      expect { build_version(status: nil) }
        .to raise_error(Metatron::Versioning::RegistryError, /invalid status nil/)
    end

    it "rejects a non-string status" do
      expect { build_version(status: 42) }
        .to raise_error(Metatron::Versioning::RegistryError, /invalid status 42/)
    end

    it "rejects a non-ParameterRule schema entry" do
      expect { build_version(schema: { spec: "not a rule" }) }
        .to raise_error(Metatron::Versioning::RegistryError, /ParameterRule/)
    end

    it "rejects a non-String forbidden hint" do
      expect { build_version(forbidden: { spec: 42 }) }
        .to raise_error(Metatron::Versioning::RegistryError, /forbidden/)
    end

    it "rejects a non-callable validator" do
      expect { build_version(validator: "not callable") }
        .to raise_error(Metatron::Versioning::RegistryError, /validator/)
    end
  end

  describe "lifecycle predicates" do
    it "reports stable" do
      expect(build_version).to be_stable
    end

    it "reports beta" do
      expect(build_version(status: :beta)).to be_beta
    end

    it "reports alpha" do
      expect(build_version(status: :alpha)).to be_alpha
    end

    it "reports deprecated" do
      expect(build_version(status: :deprecated)).to be_deprecated
    end

    it "reports removed" do
      expect(build_version(status: :removed)).to be_removed
    end
  end

  describe "#rule_at" do
    it "walks the schema to find a rule" do
      rule = build_version.rule_at("spec.replicas")
      expect(rule.type).to eq(Integer)
    end

    it "raises UnknownParameterError for a missing path" do
      expect { build_version.rule_at("spec.bogus") }
        .to raise_error(Metatron::Versioning::UnknownParameterError, /no rule for path/)
    end
  end

  describe "#validate!" do
    it "accepts a valid resource" do
      expect(build_version.validate!(kind: "TestKind", resource: valid_resource)).to be(true)
    end

    it "rejects a non-Hash resource" do
      expect { build_version.validate!(kind: "TestKind", resource: "nope") }
        .to raise_error(Metatron::Versioning::ValidationError, /must be a Hash/)
    end

    it "rejects an apiVersion mismatch" do
      resource = valid_resource.merge(apiVersion: "v9")
      expect { build_version.validate!(kind: "TestKind", resource:) }
        .to raise_error(
          Metatron::Versioning::ValidationError,
          /apiVersion does not match supported version "v1"/
        )
    end

    it "rejects a kind mismatch" do
      resource = valid_resource.merge(kind: "OtherKind")
      expect { build_version.validate!(kind: "TestKind", resource:) }
        .to raise_error(Metatron::Versioning::ValidationError, /kind "OtherKind" does not match/)
    end

    it "rejects a missing metadata block" do
      resource = valid_resource.reject { _1 == :metadata }
      expect { build_version.validate!(kind: "TestKind", resource:) }
        .to raise_error(Metatron::Versioning::MissingParameterError, /metadata/)
    end

    it "rejects a missing name" do
      resource = valid_resource.merge(metadata: { labels: {} })
      expect { build_version.validate!(kind: "TestKind", resource:) }
        .to raise_error(Metatron::Versioning::MissingParameterError, /metadata\.name/)
    end

    it "rejects an empty name" do
      resource = valid_resource.merge(metadata: { name: "  " })
      expect { build_version.validate!(kind: "TestKind", resource:) }
        .to raise_error(Metatron::Versioning::InvalidParameterError, /metadata\.name/)
    end

    it "rejects a non-string name" do
      resource = valid_resource.merge(metadata: { name: 42 })
      expect { build_version.validate!(kind: "TestKind", resource:) }
        .to raise_error(Metatron::Versioning::InvalidParameterError, /metadata\.name/)
    end

    it "rejects an invalid label key" do
      resource = valid_resource.merge(metadata: { name: "test", labels: { "not a label!" => "v" } })
      expect { build_version.validate!(kind: "TestKind", resource:) }
        .to raise_error(Metatron::Versioning::InvalidParameterError,
                        /metadata\.labels.*invalid key/)
    end

    it "rejects an invalid label value" do
      resource = valid_resource.merge(metadata: { name: "test", labels: { foo: "not a value!" } })
      expect { build_version.validate!(kind: "TestKind", resource:) }
        .to raise_error(Metatron::Versioning::InvalidParameterError,
                        /metadata\.labels.*invalid value/)
    end

    it "accepts empty label values" do
      resource = valid_resource.merge(metadata: { name: "test", labels: { foo: "" } })
      expect(build_version.validate!(kind: "TestKind", resource:)).to be(true)
    end

    it "rejects a non-string label value" do
      resource = valid_resource.merge(metadata: { name: "test", labels: { foo: 42 } })
      expect { build_version.validate!(kind: "TestKind", resource:) }
        .to raise_error(Metatron::Versioning::InvalidParameterError, /must be a String/)
    end

    it "accepts valid label keys and values" do
      metadata = {
        name: "test",
        labels: {
          "metatron.therubyist.org/name": "test",
          "app.kubernetes.io/part-of": "test-app",
          them: "hills"
        }
      }
      resource = valid_resource.merge(metadata:)
      expect(build_version.validate!(kind: "TestKind", resource:)).to be(true)
    end

    it "rejects an invalid annotation key" do
      resource = valid_resource.merge(metadata: { name: "test",
                                                  annotations: { "bad key!" => "v" } })
      expect { build_version.validate!(kind: "TestKind", resource:) }
        .to raise_error(Metatron::Versioning::InvalidParameterError,
                        /metadata\.annotations.*invalid key/)
    end

    it "accepts valid annotation keys and values" do
      resource = valid_resource.merge(metadata: { name: "test",
                                                  annotations: { "a.test/foo": "bar" } })
      expect(build_version.validate!(kind: "TestKind", resource:)).to be(true)
    end

    it "rejects an invalid namespace" do
      resource = valid_resource.merge(metadata: { name: "test", namespace: "Not A Namespace!" })
      expect { build_version.validate!(kind: "TestKind", resource:) }
        .to raise_error(Metatron::Versioning::InvalidParameterError, /metadata\.namespace/)
    end

    it "accepts a valid namespace" do
      resource = valid_resource.merge(metadata: { name: "test", namespace: "test-namespace" })
      expect(build_version.validate!(kind: "TestKind", resource:)).to be(true)
    end

    it "rejects unknown metadata keys" do
      resource = valid_resource.merge(metadata: { name: "test", bogus: "x" })
      expect { build_version.validate!(kind: "TestKind", resource:) }
        .to raise_error(Metatron::Versioning::UnsupportedParameterError, /metadata\.bogus/)
    end

    it "rejects a missing required schema key" do
      resource = valid_resource.reject { _1 == :spec }
      expect { build_version.validate!(kind: "TestKind", resource:) }
        .to raise_error(Metatron::Versioning::MissingParameterError, /spec/)
    end

    it "rejects an unknown root key" do
      resource = valid_resource.merge(bogus: "x")
      expect { build_version.validate!(kind: "TestKind", resource:) }
        .to raise_error(Metatron::Versioning::UnsupportedParameterError,
                        /unsupported parameter "bogus"/)
    end

    it "validates nested schema values" do
      resource = valid_resource.merge(spec: { replicas: -1 })
      expect { build_version.validate!(kind: "TestKind", resource:) }
        .to raise_error(Metatron::Versioning::InvalidParameterError, /spec\.replicas/)
    end

    it "runs the version-level validator" do
      version = build_version(validator: ->(_resource) { "custom failure" })
      expect { version.validate!(kind: "TestKind", resource: valid_resource) }
        .to raise_error(Metatron::Versioning::ValidationError, /custom failure/)
    end

    it "accepts a nil version-level validator result" do
      version = build_version(validator: ->(_resource) {})
      expect(version.validate!(kind: "TestKind", resource: valid_resource)).to be(true)
    end
  end
end
