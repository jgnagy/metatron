# frozen_string_literal: true

module Metatron
  module Versioning
    # A recursive description of one rendered field: type, requiredness,
    # scalar bounds and allowed values, nested properties and items, and
    # optional forbidden keys and custom validator.
    #
    # A bare `rule(type: Hash)` is permissive pass-through: any keys are
    # accepted. A Hash rule is closed only when `properties` is present with
    # `additional_properties: false` (the default).
    class ParameterRule
      attr_reader :type, :required, :properties, :items, :additional_properties,
                  :enum, :minimum, :maximum, :min_items, :forbidden, :validator

      # rubocop:disable Metrics/ParameterLists
      def initialize(type: nil, required: false, properties: nil, items: nil,
                     additional_properties: false, enum: nil, minimum: nil,
                     maximum: nil, min_items: nil, forbidden: {}, validator: nil)
        # rubocop:enable Metrics/ParameterLists
        @type = type
        @required = required
        @properties = properties&.transform_keys(&:to_sym)
        @items = items
        @additional_properties = additional_properties
        @enum = enum
        @minimum = minimum
        @maximum = maximum
        @min_items = min_items
        @forbidden = forbidden.transform_keys(&:to_sym)
        @validator = validator

        validate_rule!
      end

      def validate!(value, path:, resource:)
        kind = resource[:kind]
        api_version = resource[:apiVersion]

        if value.nil?
          raise_missing!(path, kind, api_version) if required

          return
        end

        validate_type!(value, path, kind, api_version)
        validate_enum!(value, path, kind, api_version)
        validate_bounds!(value, path, kind, api_version)
        validate_min_items!(value, path, kind, api_version)
        check_forbidden!(value, path, kind, api_version)
        validate_properties!(value, path, resource)
        validate_items!(value, path, resource)
        validate_validator!(value, path, kind, api_version, resource)
      end

      private

      def validate_rule!
        validate_type_definition!
        validate_properties_definition!
        validate_items_definition!
        validate_additional_properties_definition!
        validate_scalar_definitions!
        validate_forbidden_definition!
        validate_validator_definition!
      end

      def validate_type_definition!
        return if type.nil? || type.is_a?(Class)
        return if type.is_a?(Array) && type.all?(Class)

        raise RegistryError, "parameter rule type must be a Class, Array of Classes, or nil"
      end

      def validate_properties_definition!
        return if properties.nil?
        return if properties.is_a?(Hash) && properties.values.all?(ParameterRule)

        raise RegistryError, "parameter rule properties must be a Hash of ParameterRule"
      end

      def validate_items_definition!
        return if items.nil? || items.is_a?(ParameterRule)

        raise RegistryError, "parameter rule items must be a ParameterRule or nil"
      end

      def validate_additional_properties_definition!
        return if [true, false].include?(additional_properties)
        return if additional_properties.is_a?(Class) || additional_properties.is_a?(ParameterRule)

        raise RegistryError,
              "parameter rule additional_properties must be true, false, " \
              "a Class, or a ParameterRule"
      end

      def validate_scalar_definitions!
        validate_enum_definition!
        validate_numeric_definition!(:minimum)
        validate_numeric_definition!(:maximum)
        validate_min_items_definition!
      end

      def validate_enum_definition!
        return if enum.nil? || enum.is_a?(Array)

        raise RegistryError, "parameter rule enum must be an Array or nil"
      end

      def validate_numeric_definition!(name)
        value = instance_variable_get("@#{name}")
        return if value.nil? || value.is_a?(Numeric)

        raise RegistryError, "parameter rule #{name} must be a Numeric or nil"
      end

      def validate_min_items_definition!
        return if min_items.nil? || (min_items.is_a?(Integer) && min_items >= 0)

        raise RegistryError, "parameter rule min_items must be a non-negative Integer or nil"
      end

      def validate_forbidden_definition!
        return if forbidden.is_a?(Hash) && forbidden.values.all?(String)

        raise RegistryError, "parameter rule forbidden must be a Hash of String hints"
      end

      def validate_validator_definition!
        return if validator.nil? || validator.respond_to?(:call)

        raise RegistryError, "parameter rule validator must be callable or nil"
      end

      def raise_missing!(path, kind, api_version)
        raise MissingParameterError.new(
          "missing required parameter \"#{path}\" for #{kind} #{api_version}",
          kind:, api_version:, path:
        )
      end

      def validate_type!(value, path, kind, api_version)
        return if type.nil?

        types = type.is_a?(Array) ? type : [type]
        return if types.any? { value.is_a?(_1) }

        label = type.is_a?(Array) ? "one of #{types.join(", ")}" : type.to_s
        raise InvalidParameterError.new(
          "parameter \"#{path}\" for #{kind} #{api_version} must be #{label}, got #{value.class}",
          kind:, api_version:, path:
        )
      end

      def validate_enum!(value, path, kind, api_version)
        return if enum.nil? || enum.include?(value)

        raise InvalidParameterError.new(
          "parameter \"#{path}\" for #{kind} #{api_version} must be one of: " \
          "#{enum.map(&:inspect).join(", ")} (got #{value.class})",
          kind:, api_version:, path:
        )
      end

      def validate_bounds!(value, path, kind, api_version)
        return if minimum.nil? && maximum.nil?
        return raise_numeric!(value, path, kind, api_version) unless value.is_a?(Numeric)
        return raise_below_minimum!(value, path, kind, api_version) if below_minimum?(value)
        return raise_above_maximum!(value, path, kind, api_version) if above_maximum?(value)

        nil
      end

      def below_minimum?(value)
        minimum && value < minimum
      end

      def above_maximum?(value)
        maximum && value > maximum
      end

      def raise_numeric!(value, path, kind, api_version)
        raise InvalidParameterError.new(
          "parameter \"#{path}\" for #{kind} #{api_version} must be a Numeric, got #{value.class}",
          kind:, api_version:, path:
        )
      end

      def raise_below_minimum!(value, path, kind, api_version)
        raise InvalidParameterError.new(
          "parameter \"#{path}\" for #{kind} #{api_version} must be >= #{minimum}, got #{value}",
          kind:, api_version:, path:
        )
      end

      def raise_above_maximum!(value, path, kind, api_version)
        raise InvalidParameterError.new(
          "parameter \"#{path}\" for #{kind} #{api_version} must be <= #{maximum}, got #{value}",
          kind:, api_version:, path:
        )
      end

      def validate_min_items!(value, path, kind, api_version)
        return if min_items.nil?

        raise_array!(value, path, kind, api_version) unless value.is_a?(Array)
        return if value.length >= min_items

        raise InvalidParameterError.new(
          "parameter \"#{path}\" for #{kind} #{api_version} must have at least #{min_items} " \
          "items, got #{value.length}",
          kind:, api_version:, path:
        )
      end

      def raise_array!(value, path, kind, api_version)
        raise InvalidParameterError.new(
          "parameter \"#{path}\" for #{kind} #{api_version} must be an Array, got #{value.class}",
          kind:, api_version:, path:
        )
      end

      def check_forbidden!(value, path, kind, api_version)
        return if forbidden.empty? || !value.is_a?(Hash)

        forbidden.each do |key, hint|
          next unless value.key?(key) || value.key?(key.to_s)

          raise UnsupportedParameterError.new(
            "unsupported parameter \"#{path}.#{key}\" for #{kind} #{api_version}: #{hint}",
            kind:, api_version:, path: "#{path}.#{key}"
          )
        end
      end

      def validate_properties!(value, path, resource)
        return unless value.is_a?(Hash)

        properties&.each do |key, rule|
          rule.validate!(value[key], path: "#{path}.#{key}", resource:)
        end
        check_additional_properties!(value, path, resource)
      end

      def check_additional_properties!(value, path, resource)
        return if additional_properties == true

        value.each do |key, nested|
          next if properties&.key?(key)

          validate_additional_property!(key, nested, path, resource)
        end
      end

      def validate_additional_property!(key, nested, path, resource)
        key_str = key.to_s
        if properties.nil?
          validate_bare_additional_property!(key_str, nested, path, resource)
        else
          validate_closed_additional_property!(key_str, nested, path, resource)
        end
      end

      def validate_bare_additional_property!(key_str, nested, path, resource)
        case additional_properties
        when false
          # bare Hash is permissive on keys
          nil
        when ParameterRule
          additional_properties.validate!(nested, path: "#{path}.#{key_str}", resource:)
        else
          check_additional_property_type!(key_str, nested, path, resource)
        end
      end

      def validate_closed_additional_property!(key_str, nested, path, resource)
        case additional_properties
        when false
          raise_unsupported_key!(key_str, path, resource)
        when ParameterRule
          additional_properties.validate!(nested, path: "#{path}.#{key_str}", resource:)
        else
          check_additional_property_type!(key_str, nested, path, resource)
        end
      end

      def raise_unsupported_key!(key_str, path, resource)
        raise UnsupportedParameterError.new(
          "unsupported parameter \"#{path}.#{key_str}\" for #{resource[:kind]} " \
          "#{resource[:apiVersion]}; allowed parameters: #{properties.keys.join(", ")}",
          kind: resource[:kind], api_version: resource[:apiVersion], path: "#{path}.#{key_str}"
        )
      end

      def check_additional_property_type!(key_str, nested, path, resource)
        return if nested.is_a?(additional_properties)

        raise InvalidParameterError.new(
          "parameter \"#{path}.#{key_str}\" for #{resource[:kind]} #{resource[:apiVersion]} " \
          "must be #{additional_properties}, got #{nested.class}",
          kind: resource[:kind], api_version: resource[:apiVersion], path: "#{path}.#{key_str}"
        )
      end

      def validate_items!(value, path, resource)
        return if items.nil? || !value.is_a?(Array)

        value.each_with_index do |item, index|
          items.validate!(item, path: "#{path}[#{index}]", resource:)
        end
      end

      def validate_validator!(value, path, kind, api_version, resource)
        return if validator.nil?

        result = validator.call(value, resource)
        return if result.nil? || result == true

        message = result.is_a?(String) ? result : "invalid value"
        raise InvalidParameterError.new(
          "parameter \"#{path}\" for #{kind} #{api_version}: #{message}",
          kind:, api_version:, path:
        )
      end
    end
  end
end
