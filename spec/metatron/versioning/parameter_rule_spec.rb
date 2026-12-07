# frozen_string_literal: true

require "metatron"

RSpec.describe Metatron::Versioning::ParameterRule do
  let(:resource) { { kind: "TestKind", apiVersion: "v1" } }

  def rule(**)
    described_class.new(**)
  end

  describe "type validation" do
    it "accepts a value of the expected type" do
      expect { rule(type: Integer).validate!(3, path: "spec.count", resource:) }.not_to raise_error
    end

    it "rejects a value of the wrong type with the class in the message" do
      expect { rule(type: Integer).validate!("three", path: "spec.count", resource:) }
        .to raise_error(
          Metatron::Versioning::InvalidParameterError,
          /parameter "spec\.count" for TestKind v1 must be Integer, got String/
        )
    end

    it "accepts any of the listed types" do
      expect do
        rule(type: [Integer, String]).validate!("three", path: "spec.count",
                                                         resource:)
      end.not_to raise_error
    end

    it "rejects a value outside the listed types" do
      expect { rule(type: [Integer, String]).validate!(3.5, path: "spec.count", resource:) }
        .to raise_error(
          Metatron::Versioning::InvalidParameterError,
          /must be one of Integer, String, got Float/
        )
    end
  end

  describe "required and nil handling" do
    it "skips a nil value for an optional rule" do
      expect do
        rule(type: Integer).validate!(nil, path: "spec.count", resource:)
      end.not_to raise_error
    end

    it "raises MissingParameterError for a nil value on a required rule" do
      expect { rule(type: Integer, required: true).validate!(nil, path: "spec.count", resource:) }
        .to raise_error(
          Metatron::Versioning::MissingParameterError,
          /missing required parameter "spec\.count" for TestKind v1/
        )
    end
  end

  describe "minimum and maximum" do
    it "accepts a value within bounds" do
      expect do
        rule(type: Integer, minimum: 0, maximum: 10).validate!(5, path: "spec.count",
                                                                  resource:)
      end.not_to raise_error
    end

    it "rejects a value below the minimum" do
      expect { rule(type: Integer, minimum: 0).validate!(-1, path: "spec.count", resource:) }
        .to raise_error(Metatron::Versioning::InvalidParameterError, /must be >= 0, got -1/)
    end

    it "rejects a value above the maximum" do
      expect { rule(type: Integer, maximum: 10).validate!(11, path: "spec.count", resource:) }
        .to raise_error(Metatron::Versioning::InvalidParameterError, /must be <= 10, got 11/)
    end

    it "rejects a non-numeric value when bounds are set" do
      expect { rule(minimum: 0).validate!("zero", path: "spec.count", resource:) }
        .to raise_error(Metatron::Versioning::InvalidParameterError,
                        /must be a Numeric, got String/)
    end
  end

  describe "enum" do
    it "accepts a value in the allowed set" do
      expect do
        rule(type: String, enum: %w[a b c]).validate!("b", path: "spec.kind",
                                                           resource:)
      end.not_to raise_error
    end

    it "rejects a value outside the allowed set without echoing the value" do
      expect do
        rule(type: String, enum: %w[a b c]).validate!("secret-value", path: "spec.kind", resource:)
      end
        .to raise_error(
          Metatron::Versioning::InvalidParameterError,
          /must be one of: "a", "b", "c" \(got String\)/
        )
    end

    it "does not echo String input values in the message" do
      expect do
        rule(type: String, enum: %w[a b]).validate!("super-secret", path: "spec.kind", resource:)
      end.to raise_error(
        Metatron::Versioning::InvalidParameterError,
        /^parameter "spec\.kind" for TestKind v1 must be one of: "a", "b" \(got String\)$/
      )
    end
  end

  describe "bare Hash rules are permissive pass-through" do
    it "accepts any keys" do
      expect do
        rule(type: Hash).validate!({ anything: 1, nested: { deep: [1, 2, 3] } },
                                   path: "spec.strategy", resource:)
      end.not_to raise_error
    end

    it "validates values against additional_properties when it is a Class" do
      bare_rule = rule(type: Hash, additional_properties: String)
      expect do
        bare_rule.validate!({ extra: "ok" }, path: "spec.strategy", resource:)
      end.not_to raise_error
    end

    it "rejects a value that is not the additional_properties Class" do
      bare_rule = rule(type: Hash, additional_properties: String)
      expect { bare_rule.validate!({ extra: 42 }, path: "spec.strategy", resource:) }
        .to raise_error(Metatron::Versioning::InvalidParameterError, /spec\.strategy\.extra/)
    end

    it "validates values against additional_properties when it is a ParameterRule" do
      bare_rule = rule(
        type: Hash,
        additional_properties: described_class.new(type: Integer, minimum: 0)
      )
      expect do
        bare_rule.validate!({ extra: 1 }, path: "spec.strategy", resource:)
      end.not_to raise_error
    end

    it "rejects a value that fails the additional_properties ParameterRule" do
      bare_rule = rule(
        type: Hash,
        additional_properties: described_class.new(type: Integer, minimum: 0)
      )
      expect { bare_rule.validate!({ extra: -1 }, path: "spec.strategy", resource:) }
        .to raise_error(Metatron::Versioning::InvalidParameterError, /spec\.strategy\.extra/)
    end

    it "reports a non-symbol key without crashing" do
      closed_rule = rule(
        type: Hash,
        properties: { replicas: described_class.new(type: Integer) }
      )
      expect { closed_rule.validate!({ 42 => "x" }, path: "spec", resource:) }
        .to raise_error(Metatron::Versioning::UnsupportedParameterError, /spec\.42/)
    end
  end

  describe "closed Hash rules" do
    let(:schema_rule) do
      rule(
        type: Hash,
        properties: {
          replicas: described_class.new(type: Integer, minimum: 0, required: true),
          name: described_class.new(type: String)
        }
      )
    end

    it "accepts known keys with valid values" do
      expect do
        schema_rule.validate!({ replicas: 2, name: "x" }, path: "spec", resource:)
      end.not_to raise_error
    end

    it "rejects an unknown key" do
      expect { schema_rule.validate!({ replicas: 2, bogus: 1 }, path: "spec", resource:) }
        .to raise_error(
          Metatron::Versioning::UnsupportedParameterError,
          /unsupported parameter "spec\.bogus" for TestKind v1; allowed parameters: replicas, name/
        )
    end

    it "accepts unknown keys when additional_properties is true" do
      open_rule = rule(
        type: Hash,
        properties: { replicas: described_class.new(type: Integer) },
        additional_properties: true
      )
      expect do
        open_rule.validate!({ replicas: 2, bogus: 1 }, path: "spec", resource:)
      end.not_to raise_error
    end

    it "validates the nested value when additional_properties is a Class" do
      typed_rule = rule(
        type: Hash,
        properties: { replicas: described_class.new(type: Integer) },
        additional_properties: String
      )
      expect do
        typed_rule.validate!({ replicas: 2, extra: "ok" }, path: "spec", resource:)
      end.not_to raise_error
    end

    it "rejects a nested value that is not the Class when additional_properties is a Class" do
      typed_rule = rule(
        type: Hash,
        properties: { replicas: described_class.new(type: Integer) },
        additional_properties: String
      )
      expect { typed_rule.validate!({ replicas: 2, extra: 42 }, path: "spec", resource:) }
        .to raise_error(Metatron::Versioning::InvalidParameterError, /spec\.extra/)
    end

    it "validates the nested value when additional_properties is a ParameterRule" do
      rule_rule = rule(
        type: Hash,
        properties: { replicas: described_class.new(type: Integer) },
        additional_properties: described_class.new(type: String)
      )
      expect do
        rule_rule.validate!({ replicas: 2, extra: "ok" }, path: "spec", resource:)
      end.not_to raise_error
    end

    it "rejects a nested value that fails the rule when additional_properties is a ParameterRule" do
      rule_rule = rule(
        type: Hash,
        properties: { replicas: described_class.new(type: Integer) },
        additional_properties: described_class.new(type: String)
      )
      expect { rule_rule.validate!({ replicas: 2, extra: 42 }, path: "spec", resource:) }
        .to raise_error(Metatron::Versioning::InvalidParameterError, /spec\.extra/)
    end

    it "validates nested property rules and reports the nested path" do
      expect { schema_rule.validate!({ replicas: -1, name: "x" }, path: "spec", resource:) }
        .to raise_error(Metatron::Versioning::InvalidParameterError,
                        /parameter "spec\.replicas" for TestKind v1/)
    end

    it "raises for a missing required nested property" do
      expect { schema_rule.validate!({ name: "x" }, path: "spec", resource:) }
        .to raise_error(Metatron::Versioning::MissingParameterError, /spec\.replicas/)
    end
  end

  describe "items" do
    it "validates array elements with indexed paths" do
      list_rule = rule(
        type: Array,
        items: described_class.new(type: Integer, minimum: 0)
      )
      expect { list_rule.validate!([1, 2, 3], path: "spec.values", resource:) }.not_to raise_error
    end

    it "reports the indexed path of a failing element" do
      list_rule = rule(
        type: Array,
        items: described_class.new(type: Integer, minimum: 0)
      )
      expect { list_rule.validate!([1, -2], path: "spec.values", resource:) }
        .to raise_error(Metatron::Versioning::InvalidParameterError, /spec\.values\[1\]/)
    end
  end

  describe "min_items" do
    it "accepts an array at or above the minimum" do
      expect do
        rule(type: Array, min_items: 2).validate!([1, 2], path: "spec.values",
                                                          resource:)
      end.not_to raise_error
    end

    it "rejects an array below the minimum" do
      expect { rule(type: Array, min_items: 2).validate!([1], path: "spec.values", resource:) }
        .to raise_error(Metatron::Versioning::InvalidParameterError,
                        /must have at least 2 items, got 1/)
    end
  end

  describe "forbidden" do
    it "rejects a known-invalid key with the hint" do
      forbidden_rule = rule(
        type: Hash,
        properties: { name: described_class.new(type: String) },
        forbidden: { legacy: "use name instead" }
      )
      expect { forbidden_rule.validate!({ name: "x", legacy: "y" }, path: "spec", resource:) }
        .to raise_error(
          Metatron::Versioning::UnsupportedParameterError,
          /unsupported parameter "spec\.legacy" for TestKind v1: use name instead/
        )
    end
  end

  describe "validator" do
    it "accepts a nil result" do
      expect do
        rule(validator: lambda { |_value, _resource|
        }).validate!(1, path: "spec.count", resource:)
      end.not_to raise_error
    end

    it "accepts a true result" do
      expect do
        rule(validator: lambda { |_value, _resource|
          true
        }).validate!(1, path: "spec.count", resource:)
      end.not_to raise_error
    end

    it "rejects a String detail" do
      expect do
        rule(validator: lambda { |_value, _resource|
          "custom failure"
        }).validate!(1, path: "spec.count", resource:)
      end
        .to raise_error(Metatron::Versioning::InvalidParameterError,
                        /spec\.count.*custom failure/)
    end
  end

  describe "rule definition validation" do
    it "rejects a non-Class type" do
      expect { rule(type: "Integer") }.to raise_error(Metatron::Versioning::RegistryError)
    end

    it "rejects non-ParameterRule properties" do
      expect do
        rule(properties: { x: "not a rule" })
      end.to raise_error(Metatron::Versioning::RegistryError)
    end

    it "rejects a non-ParameterRule items" do
      expect { rule(items: "not a rule") }.to raise_error(Metatron::Versioning::RegistryError)
    end

    it "rejects a non-Numeric minimum" do
      expect { rule(minimum: "zero") }.to raise_error(Metatron::Versioning::RegistryError)
    end

    it "rejects a non-negative min_items" do
      expect { rule(min_items: -1) }.to raise_error(Metatron::Versioning::RegistryError)
    end

    it "rejects an unsupported additional_properties type" do
      expect { rule(additional_properties: "not a class") }
        .to raise_error(Metatron::Versioning::RegistryError, /additional_properties/)
    end

    it "rejects a non-callable validator" do
      expect { rule(validator: "not callable") }.to raise_error(Metatron::Versioning::RegistryError)
    end
  end
end
