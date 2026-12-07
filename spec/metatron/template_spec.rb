# frozen_string_literal: true

require "metatron"

RSpec.describe Metatron::Template do
  describe "for class-level versioning API" do
    it "reports the nearest metatron ancestor kind" do
      expect(Metatron::Templates::Deployment.template_kind).to eq("Deployment")
    end

    it "reports the kind for unmigrated templates" do
      expect(Metatron::Templates::ConfigMap.template_kind).to eq("ConfigMap")
    end

    it "is versioned for a migrated template" do
      expect(Metatron::Templates::Deployment.versioned?).to be(true)
    end

    it "is not versioned for an unmigrated template" do
      expect(Metatron::Templates::ConfigMap.versioned?).to be(false)
    end

    it "exposes the supported api versions" do
      expect(Metatron::Templates::Deployment.supported_api_versions).to eq(["apps/v1"])
    end

    it "exposes the default api version" do
      expect(Metatron::Templates::Deployment.default_api_version).to eq("apps/v1")
    end
  end

  describe "validate!" do
    it "returns true for an unmigrated template" do
      expect(FakeConfigMap.new("test", { "foo" => "bar" }).validate!).to be(true)
    end

    it "returns true for a migrated template with valid output" do
      expect(Metatron::Templates::Deployment.new("test").validate!).to be(true)
    end
  end

  describe "for basic template behaviours" do
    it "uses the class name if it is a template" do
      actual_kind = Metatron::Templates::ConfigMap.new("test").render[:kind]
      expect(actual_kind).to eq("ConfigMap")
    end

    it "uses the closest ancestor's name if it inherits a template" do
      actual_kind = FakeConfigMap.new("test", { "foo" => "bar" }).render[:kind]
      expect(actual_kind).to eq("ConfigMap")
    end

    it "uses the closest template's name even if it includes metatron concerns" do
      actual_kind = FakeConfigMapWithInclude.new("test", { "foo" => "bar" }).render[:kind]
      expect(actual_kind).to eq("ConfigMap")
    end

    it "includes initializers from the nearest ancestor" do
      thing = FakeConfigMap.new("test", { "foo" => "bar" })
      expect(thing.annotations).to eq({}) # this is set by Concerns::Annotated#annotated_initialize
    end

    it "uses the correct base label namespace" do
      actual_labels = FakeConfigMap.new("test", { "foo" => "bar" }).render[:metadata][:labels]
      expect(actual_labels.keys).to include(:"metatron.therubyist.org/name")
    end

    it "allows using a different base label namespace" do
      FakeConfigMap.label_namespace = "example.com"
      actual_labels = FakeConfigMap.new("test", { "foo" => "bar" }).render[:metadata][:labels]
      expect(actual_labels.keys).to include(:"example.com/name")
      FakeConfigMap.label_namespace = "metatron.therubyist.org"
    end

    it "allows setting the base labels directly on template instances" do
      cm = FakeConfigMap.new("test", { "foo" => "bar" })
      cm.base_labels = { "baz" => "qux" }
      actual_labels = cm.render[:metadata][:labels]
      expect(actual_labels).to eq({ "baz" => "qux" })
    end
  end
end

class FakeConfigMapWithInclude < Metatron::Templates::ConfigMap
  include Metatron::Templates::Concerns::Namespaced
end

class FakeConfigMap < Metatron::Templates::ConfigMap; end
