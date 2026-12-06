# frozen_string_literal: true

module Metatron
  module Templates
    # The Deployment Kubernetes resource
    class Deployment < Template
      include Concerns::Annotated
      include Concerns::Namespaced
      include Concerns::PodProducer

      attr_accessor :replicas, :additional_labels, :strategy

      DEPLOYMENT_SPEC = Metatron::Versioning.rule(
        type: Hash,
        required: true,
        properties: {
          replicas: Metatron::Versioning.rule(type: Integer, minimum: 0),
          strategy: Metatron::Versioning.rule(type: Hash),
          # Closed to matchLabels only; matchExpressions would be rejected here.
          # Metatron never renders it, but widen the rule if selector ever gains it.
          selector: Metatron::Versioning.rule(
            type: Hash,
            required: true,
            properties: {
              matchLabels: Metatron::Versioning.rule(type: Hash, required: true)
            }
          ),
          template: Metatron::Versioning.rule(type: Hash, required: true)
        }
      )

      versioned_resource(
        default: "apps/v1",
        versions: {
          "apps/v1" => {
            status: :stable,
            since: "1.9",
            schema: { spec: DEPLOYMENT_SPEC }
          }
        }
      )

      def initialize(name, replicas: 2)
        super(name)
        @api_version = "apps/v1"
        @replicas = replicas
      end

      private

      def render_resource
        {
          apiVersion:,
          kind:,
          metadata: {
            name:,
            labels: base_labels.merge(additional_labels)
          }.merge(formatted_annotations).merge(formatted_namespace),
          spec: {
            replicas:,
            strategy:,
            selector: {
              matchLabels: base_labels.merge(additional_pod_match_labels)
            }
          }.merge(pod_template).compact
        }
      end
    end
  end
end
