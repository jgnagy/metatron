# frozen_string_literal: true

RSpec.describe Metatron::Template do
  describe "validation escape hatch" do
    after do
      described_class.validate = true
    end

    def invalid_deployment
      deployment = Metatron::Templates::Deployment.new("test")
      deployment.replicas = -1
      deployment
    end

    it "defaults the class setting to true" do
      expect([described_class.validate,
              Metatron::Templates::Deployment.validate,
              Metatron::Templates::ConfigMap.validate]).to eq([true, true, true])
    end

    it "validates by default" do
      expect { invalid_deployment.render }
        .to raise_error(Metatron::Versioning::InvalidParameterError,
                        %r{parameter "spec\.replicas" for Deployment apps/v1})
    end

    it "does not validate when the class setting is off" do
      described_class.validate = false
      expect { invalid_deployment.render }.not_to raise_error
    end

    it "inherits the class setting for Deployment and its subclasses" do
      described_class.validate = false
      isolated = Class.new(Metatron::Templates::Deployment)
      expect([Metatron::Templates::Deployment.validate,
              isolated.validate]).to eq([false, false])
    end

    it "can disable validation for a single class without affecting Deployment" do
      isolated = Class.new(Metatron::Templates::Deployment)
      isolated.validate = false
      expect([isolated.validate,
              Metatron::Templates::Deployment.validate]).to eq([false, true])
    end

    it "render(validate: false) skips validation when the class setting is true" do
      expect { invalid_deployment.render(validate: false) }.not_to raise_error
    end

    it "render(validate: true) forces validation when the class setting is false" do
      described_class.validate = false
      expect { invalid_deployment.render(validate: true) }
        .to raise_error(Metatron::Versioning::InvalidParameterError,
                        %r{parameter "spec\.replicas" for Deployment apps/v1})
    end

    it "validate! raises even when validation is disabled" do
      described_class.validate = false
      expect { invalid_deployment.validate! }
        .to raise_error(Metatron::Versioning::InvalidParameterError,
                        %r{parameter "spec\.replicas" for Deployment apps/v1})
    end

    it "does not validate unmigrated templates even when validation is forced" do
      expect { UnversionedBaseRenderTemplate.new("test").render(validate: true) }
        .not_to raise_error
    end
  end
end

class UnversionedBaseRenderTemplate < Metatron::Template
  def render_resource
    { apiVersion: "v1", kind: "UnversionedBaseRenderTemplate", metadata: { name: "test" } }
  end
end
