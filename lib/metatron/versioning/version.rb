# frozen_string_literal: true

module Metatron
  module Versioning
    # One supported apiVersion for a kind: lifecycle metadata and a schema
    # describing the kind-specific part of the rendered resource. The base
    # checks (apiVersion/kind identity, metadata) run before the schema.
    class Version
      VALID_STATUSES = %i[stable beta alpha deprecated removed].freeze

      attr_reader :api_version, :status, :since, :deprecated_in, :removed_in,
                  :schema, :forbidden, :validator, :notes

      # rubocop:disable Metrics/ParameterLists
      def initialize(api_version:, status: :stable, since: nil, deprecated_in: nil,
                     removed_in: nil, schema: {}, forbidden: {}, validator: nil, notes: nil)
        # rubocop:enable Metrics/ParameterLists
        @api_version = api_version
        @status = normalize_status(status)
        validate_status!(status)
        @since = since
        @deprecated_in = deprecated_in
        @removed_in = removed_in
        @schema = schema.transform_keys(&:to_sym)
        validate_schema_definition!
        @forbidden = forbidden.transform_keys(&:to_sym)
        validate_forbidden!
        @validator = validator
        validate_validator_definition!
        @notes = notes
      end

      def stable? = status == :stable

      def beta? = status == :beta

      def alpha? = status == :alpha

      def deprecated? = status == :deprecated

      def removed? = status == :removed

      # Walks the schema to find the rule for a dotted path such as
      # "spec.replicas". A missing path is a programming error.
      def rule_at(path)
        parts = path.split(".")
        rule = @schema[parts.first.to_sym]
        raise_no_rule!(path) unless rule

        parts[1..].each do |part|
          rule = rule.properties&.[](part.to_sym)
          raise_no_rule!(path) unless rule
        end
        rule
      end

      def validate!(kind:, resource:)
        validate_resource_shape!(resource)
        validate_identity!(kind:, resource:)
        MetadataValidator.validate!(resource[:metadata], kind:, api_version:)
        validate_schema!(resource)
        validate_custom_validator!(resource, kind:)
        validate_unknown_root_keys!(resource, kind:)
        true
      end

      private

      def normalize_status(status)
        return status.to_sym if status.is_a?(Symbol) || status.is_a?(String)

        nil
      end

      def validate_status!(status)
        return if VALID_STATUSES.include?(@status)

        raise RegistryError,
              "invalid status #{status.inspect}; must be one of: #{VALID_STATUSES.join(", ")}"
      end

      def validate_schema_definition!
        @schema.each do |key, rule|
          next if rule.is_a?(ParameterRule)

          raise RegistryError,
                "schema key #{key.inspect} must be a ParameterRule, got #{rule.class}"
        end
      end

      def validate_forbidden!
        return if @forbidden.values.all?(String)

        raise RegistryError, "forbidden must be a Hash of String hints"
      end

      def validate_validator_definition!
        return if @validator.nil? || @validator.respond_to?(:call)

        raise RegistryError, "validator must be callable or nil"
      end

      def validate_resource_shape!(resource)
        return if resource.is_a?(Hash)

        raise ValidationError.new(
          "resource must be a Hash, got #{resource.class}",
          api_version:
        )
      end

      def validate_identity!(kind:, resource:)
        unless resource[:apiVersion] == api_version
          raise ValidationError.new(
            "apiVersion does not match supported version \"#{api_version}\" for kind #{kind}",
            kind:, api_version:, path: "apiVersion"
          )
        end
        return if resource[:kind] == kind

        raise ValidationError.new(
          "kind \"#{resource[:kind]}\" does not match expected kind \"#{kind}\" " \
          "for apiVersion \"#{api_version}\"",
          kind:, api_version:, path: "kind"
        )
      end

      def validate_schema!(resource)
        @schema.each do |key, rule|
          rule.validate!(resource[key], path: key.to_s, resource:)
        end
      end

      def validate_custom_validator!(resource, kind:)
        return if @validator.nil?

        result = @validator.call(resource)
        return if result.nil? || result == true

        message = result.is_a?(String) ? result : "invalid resource"
        raise ValidationError.new(
          "resource for #{kind} #{api_version} is invalid: #{message}",
          kind:, api_version:
        )
      end

      def validate_unknown_root_keys!(resource, kind:)
        unknown = resource.keys - %i[apiVersion kind metadata] - @schema.keys
        return if unknown.empty?

        raise UnsupportedParameterError.new(
          "unsupported parameter \"#{unknown.first}\" for #{kind} #{api_version}; " \
          "allowed parameters: #{allowed_keys.join(", ")}",
          kind:, api_version:, path: unknown.first.to_s
        )
      end

      def allowed_keys
        ["apiVersion", "kind", "metadata", *@schema.keys.map(&:to_s)]
      end

      def raise_no_rule!(path)
        raise UnknownParameterError.new(
          "no rule for path \"#{path}\" in #{api_version}",
          api_version:, path:
        )
      end
    end
  end
end
