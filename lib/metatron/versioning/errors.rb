# frozen_string_literal: true

module Metatron
  # Errors raised by the resource versioning framework. All versioning errors
  # inherit from ArgumentError so existing rescue patterns keep working.
  module Versioning
    class Error < ArgumentError; end

    class RegistryError < Error; end

    class UnknownKindError < RegistryError; end

    class UnknownVersionError < RegistryError; end

    class InvalidVersionError < RegistryError; end

    class RemovedVersionError < RegistryError; end

    # Raised when a rendered resource fails validation against a version.
    # Carries the kind, api_version, and path for structured access.
    class ValidationError < Error
      attr_reader :kind, :api_version, :path

      def initialize(message, kind: nil, api_version: nil, path: nil)
        @kind = kind
        @api_version = api_version
        @path = path
        super(message)
      end
    end

    class UnknownParameterError < ValidationError; end

    class UnsupportedParameterError < ValidationError; end

    class MissingParameterError < ValidationError; end

    class InvalidParameterError < ValidationError; end
  end
end
