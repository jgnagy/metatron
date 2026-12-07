# frozen_string_literal: true

# Standard Library requirements
require "resolv"
require "securerandom"
require "time"
require "logger"

# external requirements
require "base64"

# The top-level module for Metatron
module Metatron
  # Default request body limit (1 MiB). Override via
  # METATRON_MAX_REQUEST_BODY_BYTES or Metatron.max_body_bytes=.
  DEFAULT_MAX_BYTES = 1_048_576

  class Error < StandardError; end
  class PayloadTooLarge < Error; end
  class ConfigError < Error; end

  singleton_class.attr_accessor :max_body_bytes, :logger
  self.max_body_bytes = ENV.fetch("METATRON_MAX_REQUEST_BODY_BYTES", DEFAULT_MAX_BYTES).to_i
  self.logger = Logger.new($stdout, level: ENV.fetch("LOG_LEVEL", :warn))
end

# Internal requirements
require "metatron/version"
require "metatron/versioning"
require "metatron/problem"
require "metatron/middleware/auth"
require "metatron/middleware/body_limit"
require "metatron/template"
require "metatron/templates/concerns/annotated"
require "metatron/templates/concerns/namespaced"
require "metatron/templates/concerns/pod_producer"
require "metatron/templates/concerns/route_resource"
require "metatron/templates/container"
require "metatron/templates/pod"
require "metatron/templates/job"
require "metatron/templates/config_map"
require "metatron/templates/cluster_role"
require "metatron/templates/cluster_role_binding"
require "metatron/templates/cron_job"
require "metatron/templates/daemon_set"
require "metatron/templates/deployment"
require "metatron/templates/gateway"
require "metatron/templates/gateway/listener"
require "metatron/templates/grpc_route"
require "metatron/templates/grpc_route/rule"
require "metatron/templates/grpc_route/filter"
require "metatron/templates/horizontal_pod_autoscaler"
require "metatron/templates/http_route"
require "metatron/templates/http_route/rule"
require "metatron/templates/http_route/filter"
require "metatron/templates/ingress"
require "metatron/templates/tcp_route"
require "metatron/templates/tcp_route/rule"
require "metatron/templates/tls_route"
require "metatron/templates/tls_route/rule"
require "metatron/templates/udp_route"
require "metatron/templates/udp_route/rule"
require "metatron/templates/limit_range"
require "metatron/templates/namespace"
require "metatron/templates/network_policy"
require "metatron/templates/persistent_volume_claim"
require "metatron/templates/priority_class"
require "metatron/templates/replica_set"
require "metatron/templates/resource_quota"
require "metatron/templates/role"
require "metatron/templates/role_binding"
require "metatron/templates/secret"
require "metatron/templates/service"
require "metatron/templates/service_account"
require "metatron/templates/stateful_set"
require "metatron/templates/volume_snapshot"
require "metatron/templates/volume_snapshot_content"
require "metatron/controller"
require "metatron/composite_controller"
require "metatron/controllers/ping"
require "metatron/railtie" if defined? Rails::Railtie
