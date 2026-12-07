# frozen_string_literal: true

module Metatron
  module Versioning
    # Validates the metadata block of a rendered resource: non-empty name,
    # namespace syntax, label/annotation key and value syntax, and unknown
    # metadata keys. Only keys Metatron renders are accepted.
    module MetadataValidator
      LABEL_NAME = /\A[A-Za-z0-9](?:[-A-Za-z0-9_.]*[A-Za-z0-9])?\z/
      LABEL_PREFIX = /\A[a-z0-9](?:[-a-z0-9]*[a-z0-9])?(?:\.[a-z0-9](?:[-a-z0-9]*[a-z0-9])?)*\z/
      NAMESPACE = /\A[a-z0-9](?:[-a-z0-9]*[a-z0-9])?\z/
      ALLOWED_KEYS = %i[name namespace labels annotations].freeze

      class << self
        def validate!(metadata, kind:, api_version:)
          raise_missing_metadata!(kind, api_version) unless metadata.is_a?(Hash)

          validate_name!(metadata[:name], kind, api_version)
          validate_namespace!(metadata[:namespace], kind, api_version)
          validate_map_if_present(
            metadata[:labels], path: "metadata.labels", map_kind: "label", kind:, api_version:
          )
          validate_map_if_present(
            metadata[:annotations],
            path: "metadata.annotations", map_kind: "annotation", kind:, api_version:
          )
          validate_unknown_keys!(metadata, kind, api_version)
        end

        private

        def raise_missing_metadata!(kind, api_version)
          raise MissingParameterError.new(
            "missing required parameter \"metadata\" for #{kind} #{api_version}",
            kind:, api_version:, path: "metadata"
          )
        end

        def validate_name!(name, kind, api_version)
          return raise_missing_name!(kind, api_version) if name.nil?
          return if name.is_a?(String) && !name.strip.empty?

          raise InvalidParameterError.new(
            "parameter \"metadata.name\" for #{kind} #{api_version} must be a non-empty String",
            kind:, api_version:, path: "metadata.name"
          )
        end

        def raise_missing_name!(kind, api_version)
          raise MissingParameterError.new(
            "missing required parameter \"metadata.name\" for #{kind} #{api_version}",
            kind:, api_version:, path: "metadata.name"
          )
        end

        def validate_namespace!(namespace, kind, api_version)
          return if namespace.nil?

          valid = namespace.is_a?(String) && namespace.length <= 63 && namespace.match?(NAMESPACE)
          return if valid

          raise InvalidParameterError.new(
            "parameter \"metadata.namespace\" for #{kind} #{api_version} must be a valid " \
            "Kubernetes namespace (DNS label, max 63 characters)",
            kind:, api_version:, path: "metadata.namespace"
          )
        end

        def validate_map_if_present(map, path:, map_kind:, kind:, api_version:)
          return if map.nil?

          validate_map!(map, path:, map_kind:, kind:, api_version:)
        end

        def validate_map!(map, path:, map_kind:, kind:, api_version:)
          raise_not_hash!(map, path, kind, api_version) unless map.is_a?(Hash)

          map.each do |key, value|
            validate_entry!(key.to_s, value, path, map_kind, kind, api_version)
          end
        end

        def validate_entry!(key_str, value, path, map_kind, kind, api_version)
          validate_key!(key_str, path, map_kind, kind, api_version)
          validate_value!(key_str, value, path, map_kind, kind, api_version)
        end

        def validate_key!(key_str, path, map_kind, kind, api_version)
          return if valid_key?(key_str)

          raise_invalid_key!(key_str, path, map_kind, kind, api_version)
        end

        def validate_value!(key_str, value, path, map_kind, kind, api_version)
          raise_invalid_value!(key_str, path, kind, api_version) unless value.is_a?(String)
          return if valid_label_value?(value, map_kind)

          raise_invalid_label_value!(key_str, path, kind, api_version)
        end

        def raise_not_hash!(map, path, kind, api_version)
          raise InvalidParameterError.new(
            "parameter \"#{path}\" for #{kind} #{api_version} must be a Hash, got #{map.class}",
            kind:, api_version:, path:
          )
        end

        def raise_invalid_key!(key_str, path, map_kind, kind, api_version)
          raise InvalidParameterError.new(
            "parameter \"#{path}\" for #{kind} #{api_version} has an invalid key " \
            "\"#{key_str}\": must be a valid Kubernetes #{map_kind} key",
            kind:, api_version:, path:
          )
        end

        def raise_invalid_value!(key_str, path, kind, api_version)
          raise InvalidParameterError.new(
            "parameter \"#{path}\" for #{kind} #{api_version} has an invalid value " \
            "for key \"#{key_str}\": must be a String",
            kind:, api_version:, path:
          )
        end

        def raise_invalid_label_value!(key_str, path, kind, api_version)
          raise InvalidParameterError.new(
            "parameter \"#{path}\" for #{kind} #{api_version} has an invalid value " \
            "for key \"#{key_str}\": must be a valid Kubernetes label value",
            kind:, api_version:, path:
          )
        end

        def valid_key?(key)
          return false if key.empty? || key.length > 253
          return key.length <= 63 && key.match?(LABEL_NAME) unless key.include?("/")

          validate_prefixed_key!(key)
        end

        def validate_prefixed_key!(key)
          prefix, name = key.split("/", 2)
          return false if prefix.empty? || prefix.length > 253
          return false if name.nil? || name.empty? || name.length > 63

          prefix.match?(LABEL_PREFIX) && name.match?(LABEL_NAME)
        end

        def valid_label_value?(value, map_kind)
          return true if map_kind == "annotation" || value.empty?

          value.length <= 63 && value.match?(LABEL_NAME)
        end

        def validate_unknown_keys!(metadata, kind, api_version)
          unknown = metadata.keys - ALLOWED_KEYS
          return if unknown.empty?

          raise UnsupportedParameterError.new(
            "unsupported parameter \"metadata.#{unknown.first}\" for #{kind} #{api_version}; " \
            "allowed metadata keys: #{ALLOWED_KEYS.join(", ")}",
            kind:, api_version:, path: "metadata.#{unknown.first}"
          )
        end
      end
    end
  end
end
