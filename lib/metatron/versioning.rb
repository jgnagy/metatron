# frozen_string_literal: true

require "metatron/versioning/errors"
require "metatron/versioning/parameter_rule"
require "metatron/versioning/metadata_validator"
require "metatron/versioning/version"
require "metatron/versioning/kind"
require "metatron/versioning/registry"

module Metatron
  # Per-kind version registry: supported versions, lifecycle metadata, and
  # per-version parameter rules. The runtime registry is the single source
  # of truth for what a migrated template may render.
  module Versioning
    def self.registry
      @registry ||= Registry.new
    end

    def self.rule(**)
      ParameterRule.new(**)
    end
  end
end
