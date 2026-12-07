# frozen_string_literal: true

module Metatron
  # Base class for templating Kubernetes resources
  class Template
    attr_accessor :api_version, :name, :additional_labels
    attr_reader :kind
    attr_writer :base_labels

    class << self
      attr_writer :label_namespace, :validate

      def label_namespace
        @label_namespace ||= "metatron.therubyist.org"
      end

      def initializer(*args)
        @initializers ||= []
        @initializers += args
      end

      def initializers
        @initializers ||= []
      end

      def nearest_metatron_ancestor
        return self if metatron_template_class?

        ancestors.find { _1.respond_to?(:metatron_template_class?) && _1.metatron_template_class? }
      end

      def metatron_template_class?
        return true if name == "Metatron::Template"
        return false if name.start_with?("Metatron::Templates::Concerns")

        name.start_with?("Metatron::Templates::")
      end

      # Called in the class body of a migrated template to register the kind's
      # supported versions and rules with the runtime registry.
      def versioned_resource(default:, versions:, allow_removed: true)
        Versioning.registry.register(
          kind: template_kind,
          default:,
          versions:,
          allow_removed:
        )
      end

      def versioned? = Versioning.registry.registered?(template_kind)

      # "Deployment", not "Metatron::Templates::Deployment". Subclasses of a
      # template report their nearest Metatron ancestor, matching #kind.
      def template_kind
        nearest_metatron_ancestor.name.split("::").last
      end

      def supported_api_versions
        Versioning.registry.supported_api_versions(template_kind)
      end

      def default_api_version
        Versioning.registry.default_api_version(template_kind)
      end

      # Class-level switch controlling whether migrated templates
      # validate their rendered resources. Defaults to true (strict).
      # A class without its own setting follows the nearest ancestor
      # that defines one.
      def validate
        if instance_variable_defined?(:@validate)
          @validate
        elsif superclass.respond_to?(:validate)
          superclass.validate
        else
          true
        end
      end
    end

    def initialize(name)
      unless name.is_a?(String) && !name.strip.empty?
        raise ArgumentError, "name must be a non-empty string"
      end

      @name = name
      @api_version = "v1"
      @kind = find_kind
      @additional_labels = {}
      run_initializers
    end

    alias apiVersion api_version

    def base_labels
      @base_labels || { "#{label_namespace}/name": name }
    end

    # Public entry point. Migrated templates implement #render_resource and
    # get their render validated against the runtime registry unless
    # validation is disabled for this call. Pass validate: false to skip
    # validation for this render, or validate: true to force it.
    def render(validate: nil)
      resource = render_resource
      validate_rendered!(resource) if validates_render?(validate)
      resource
    end

    # Validates without requiring the caller to keep the rendered hash.
    # Returns true; raises on failure. Unmigrated templates return true.
    # validate! is an explicit request, so it always validates,
    # regardless of the class-level switch or per-render overrides.
    def validate!
      return true unless self.class.versioned?

      validate_rendered!(render_resource)
      true
    end

    private

    # Migrated templates implement this instead of #render.
    def render_resource
      raise NotImplementedError, "#{self.class} must implement #render_resource"
    end

    def validate_rendered!(resource)
      return resource unless self.class.versioned?

      Versioning.registry.resolve(kind: @kind, api_version: @api_version).validate!(kind: @kind,
                                                                                    resource:)
      resource
    end

    # Whether #render should validate the rendered resource for this call:
    # an explicit validate: true/false override wins; nil follows the
    # class-level setting.
    def validates_render?(validate_option)
      return self.class.validate if validate_option.nil?

      validate_option
    end

    # defers to the nearest metatron ancestor to determine the label namespace
    def label_namespace = self.class.label_namespace

    def run_initializers
      self.class.nearest_metatron_ancestor.initializers.each { send(_1.to_sym) }
    end

    def find_kind = self.class.nearest_metatron_ancestor.name.split("::").last
  end
end
