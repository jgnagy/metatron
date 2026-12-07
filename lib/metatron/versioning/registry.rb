# frozen_string_literal: true

module Metatron
  module Versioning
    # Registration and lookup for per-kind version definitions. The runtime
    # registry is the single source of truth for supported versions and rules.
    class Registry
      def initialize
        @kinds = {}
      end

      # Accepts raw hashes from the DSL, normalizes them into Kind/Version/
      # ParameterRule objects, and stores the result by kind. Re-registering
      # the same kind replaces the previous entry so Rails code reloading does
      # not accumulate duplicate registrations.
      def register(kind:, default:, versions:, allow_removed: true)
        normalized = versions.to_h do |api_version, definition|
          [api_version, normalize_version!(api_version, definition)]
        end
        kind_obj = Kind.new(kind:, default:, versions: normalized, allow_removed:)
        @kinds[kind] = kind_obj
        kind_obj
      end

      def fetch(kind)
        @kinds[kind] || raise(UnknownKindError, unknown_kind_message(kind))
      end

      def registered?(kind) = @kinds.key?(kind)

      # nil means "use the default". A non-String or empty string is an
      # InvalidVersionError; an unregistered version is an UnknownVersionError.
      def resolve(kind:, api_version: nil)
        kind_obj = fetch(kind)
        if api_version.nil?
          kind_obj.default_version
        elsif !api_version.is_a?(String) || api_version.strip.empty?
          raise InvalidVersionError,
                "api_version must be a non-empty String, got #{api_version.class}"
        else
          version = kind_obj.version(api_version)
          raise_removed!(kind, api_version) if version.removed? && !kind_obj.allow_removed

          version
        end
      end

      def default_api_version(kind) = fetch(kind).default_api_version

      def supported_api_versions(kind) = fetch(kind).supported_versions

      def all = @kinds.dup

      private

      def normalize_version!(api_version, definition)
        if definition.is_a?(Version)
          unless definition.api_version == api_version
            raise_mismatched_version!(api_version,
                                      definition)
          end

          return definition
        end
        if definition.is_a?(Hash) && definition.key?(:api_version)
          raise_api_version_override!(api_version)
        end

        Version.new(api_version:, **definition)
      end

      def raise_mismatched_version!(api_version, definition)
        raise RegistryError,
              "version #{api_version} has api_version \"#{definition.api_version}\"; " \
              "the definition api_version must match the registry key"
      end

      def raise_api_version_override!(api_version)
        raise RegistryError,
              "version #{api_version} must not set api_version in the definition; " \
              "the registry key is the api_version"
      end

      def unknown_kind_message(kind)
        "unknown kind \"#{kind}\"; registered kinds: #{@kinds.keys.join(", ")}"
      end

      def raise_removed!(kind, api_version)
        raise RemovedVersionError,
              "api_version \"#{api_version}\" for kind #{kind} is marked removed " \
              "and allow_removed is false"
      end
    end
  end
end
