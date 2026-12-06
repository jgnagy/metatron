# frozen_string_literal: true

module Metatron
  module Versioning
    # One Kubernetes kind: the default version plus the set of registered
    # versions, keyed by api_version.
    class Kind
      attr_reader :kind, :default, :versions, :allow_removed

      def initialize(kind:, default:, versions:, allow_removed: true)
        validate_kind!(kind)
        validate_versions!(kind, versions)
        validate_default!(kind, default, versions)

        @kind = kind
        @default = default
        @versions = versions
        @allow_removed = allow_removed
      end

      def version(api_version)
        version = @versions[api_version]
        return version if version

        raise UnknownVersionError,
              "unsupported api_version \"#{api_version}\" for kind #{kind}; " \
              "supported versions: #{supported_versions.join(", ")}"
      end

      def default_version = @versions[@default]

      def supported_versions = @versions.keys

      def default_api_version = @default

      private

      def validate_kind!(kind)
        return if kind.is_a?(String) && !kind.strip.empty?

        raise RegistryError, "kind must be a non-empty String"
      end

      def validate_versions!(kind, versions)
        unless versions.is_a?(Hash) && !versions.empty?
          raise RegistryError, "kind #{kind} must register at least one version"
        end

        versions.each do |api_version, version|
          unless api_version.is_a?(String) && !api_version.strip.empty?
            raise RegistryError, "version keys must be non-empty Strings"
          end
          unless version.is_a?(Version)
            raise RegistryError, "version #{api_version} must be a Version, got #{version.class}"
          end
        end
      end

      def validate_default!(kind, default, versions)
        return if versions.key?(default)

        raise RegistryError,
              "default version \"#{default}\" is not one of the registered versions for #{kind}"
      end
    end
  end
end
