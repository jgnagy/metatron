# frozen_string_literal: true

RSpec.describe Metatron::Templates::Deployment do
  describe "for simple deployments" do
    let(:deployment) do
      dep = described_class.new("test")

      container = Metatron::Templates::Container.new("app")

      dep.containers << container
      dep
    end

    let(:rendered_deployment) do
      {
        apiVersion: "apps/v1",
        kind: "Deployment",
        metadata: { labels: { "metatron.therubyist.org/name": "test" }, name: "test" },
        spec: {
          replicas: 2,
          selector: { matchLabels: { "metatron.therubyist.org/name": "test" } },
          template: {
            metadata: { labels: { "metatron.therubyist.org/name": "test" } },
            spec: {
              containers: [
                {
                  image: "gcr.io/google_containers/pause",
                  imagePullPolicy: "IfNotPresent",
                  name: "app",
                  stdin: true,
                  tty: true
                }
              ]
            }
          }
        }
      }
    end

    it "produces a hash" do
      expect(deployment.render).to be_a(Hash)
    end

    it "renders properly" do
      expect(deployment.render).to eq(rendered_deployment)
    end
  end

  describe "for complex deployments" do
    let(:deployment) do
      dep = described_class.new("test")

      container = Metatron::Templates::Container.new("app")
      container.image = "some.registry/some/image:tag"
      container.volume_mounts = [{ mountPath: "/tmp", name: "tmpvol" }]
      container.env = { REDIS: "redis:6379", LOG_LEVEL: "DEBUG" }
      container.ports = [{ name: "web", containerPort: 8080 }]
      container.resources = {
        limits: { cpu: "500m", memory: "512Mi" },
        requests: { cpu: "10m", memory: "64Mi" }
      }
      container.probes = {
        readinessProbe: {
          httpGet: { path: "/ping", port: "web" },
          periodSeconds: 5,
          failureThreshold: 3
        }
      }
      container.security_context = {
        privileged: false,
        runAsNonRoot: true,
        readOnlyRootFilesystem: true,
        capabilities: { drop: ["all"] }
      }

      dep.containers << container

      init_container = Metatron::Templates::Container.new("init")
      init_container.image = "some.registry/some/otherimage:tag"
      init_container.env = { LOG_LEVEL: "DEBUG" }

      dep.init_containers << init_container

      dep.annotations = { "a.test/foo": "bar" }
      dep.additional_labels = { "app.kubernetes.io/part-of": "test-app" }
      dep.namespace = "test-namespace"
      dep.replicas = 10
      dep.strategy = { type: "RollingUpdate", rollingUpdate: { maxSurge: 1, maxUnavailable: 0 } }
      dep.additional_pod_labels = { them: "hills", thing: "swamp" }
      dep.additional_pod_match_labels = { thing: "swamp" }
      dep.security_context = { runAsUser: 1000, runAsGroup: 1000 }
      dep.volumes = [{ name: "tmpvol", emptyDir: {} }]

      dep
    end

    let(:rendered_deployment) do
      {
        apiVersion: "apps/v1",
        kind: "Deployment",
        metadata: {
          annotations: { "a.test/foo": "bar" },
          labels: {
            "app.kubernetes.io/part-of": "test-app",
            "metatron.therubyist.org/name": "test"
          },
          name: "test",
          namespace: "test-namespace"
        },
        spec: {
          replicas: 10,
          strategy: { type: "RollingUpdate", rollingUpdate: { maxSurge: 1, maxUnavailable: 0 } },
          selector: {
            matchLabels: { "metatron.therubyist.org/name": "test", thing: "swamp" }
          },
          template: {
            metadata: {
              labels: { "metatron.therubyist.org/name": "test", them: "hills", thing: "swamp" }
            },
            spec: {
              containers: [
                {
                  env: [
                    { name: :REDIS, value: "redis:6379" },
                    { name: :LOG_LEVEL, value: "DEBUG" }
                  ],
                  image: "some.registry/some/image:tag",
                  imagePullPolicy: "IfNotPresent",
                  name: "app",
                  ports: [{ containerPort: 8080, name: "web" }],
                  readinessProbe: {
                    failureThreshold: 3,
                    httpGet: { path: "/ping", port: "web" },
                    periodSeconds: 5
                  },
                  resources: {
                    limits: { cpu: "500m", memory: "512Mi" },
                    requests: { cpu: "10m", memory: "64Mi" }
                  },
                  securityContext: {
                    capabilities: { drop: ["all"] },
                    privileged: false,
                    readOnlyRootFilesystem: true,
                    runAsNonRoot: true
                  },
                  stdin: true,
                  tty: true,
                  volumeMounts: [{ mountPath: "/tmp", name: "tmpvol" }]
                }
              ],
              initContainers: [
                {
                  image: "some.registry/some/otherimage:tag",
                  imagePullPolicy: "IfNotPresent",
                  name: "init",
                  stdin: true,
                  tty: true,
                  env: [{ name: :LOG_LEVEL, value: "DEBUG" }]
                }
              ],
              securityContext: { runAsGroup: 1000, runAsUser: 1000 },
              volumes: [{ emptyDir: {}, name: "tmpvol" }]
            }
          }
        }
      }
    end

    it "produces a hash" do
      expect(deployment.render).to be_a(Hash)
    end

    it "renders properly" do
      expect(deployment.render).to eq(rendered_deployment)
    end
  end

  describe "api versioning" do
    let(:deployment) { described_class.new("test") }

    let(:match_expressions_resource) do
      {
        apiVersion: "apps/v1",
        kind: "Deployment",
        metadata: { name: "test" },
        spec: {
          replicas: 2,
          selector: {
            matchLabels: { "metatron.therubyist.org/name": "test" },
            matchExpressions: [{ key: "tier", operator: "In", values: ["frontend"] }]
          },
          template: {}
        }
      }
    end

    it "defaults to apps/v1" do
      expect(deployment.api_version).to eq("apps/v1")
    end

    it "renders the apiVersion of apps/v1" do
      expect(deployment.render[:apiVersion]).to eq("apps/v1")
    end

    it "renders valid overrides" do
      deployment.replicas = 5
      deployment.strategy = { type: "Recreate" }
      expect(deployment.render[:spec][:replicas]).to eq(5)
    end

    it "renders a free-form strategy hash" do
      deployment.strategy = { type: "RollingUpdate",
                              rollingUpdate: { maxSurge: 1, maxUnavailable: 0 } }
      expect(deployment.render[:spec][:strategy]).to eq(
        { type: "RollingUpdate", rollingUpdate: { maxSurge: 1, maxUnavailable: 0 } }
      )
    end

    it "rejects a negative replica count at render" do
      deployment.replicas = -1
      expect { deployment.render }
        .to raise_error(
          Metatron::Versioning::InvalidParameterError,
          %r{parameter "spec\.replicas" for Deployment apps/v1 must be >= 0, got -1}
        )
    end

    it "rejects a string replica count at render" do
      deployment.replicas = "two"
      expect { deployment.render }
        .to raise_error(
          Metatron::Versioning::InvalidParameterError,
          %r{parameter "spec\.replicas" for Deployment apps/v1 must be Integer, got String}
        )
    end

    it "rejects a non-Hash strategy at render" do
      deployment.strategy = "bad"
      expect { deployment.render }
        .to raise_error(
          Metatron::Versioning::InvalidParameterError,
          %r{parameter "spec\.strategy" for Deployment apps/v1 must be Hash, got String}
        )
    end

    it "rejects an empty name at render" do
      deployment.name = "  "
      expect { deployment.render }
        .to raise_error(Metatron::Versioning::InvalidParameterError, /metadata\.name/)
    end

    it "rejects a non-string name at render" do
      deployment.name = 42
      expect { deployment.render }
        .to raise_error(Metatron::Versioning::InvalidParameterError, /metadata\.name/)
    end

    it "rejects a missing name at render" do
      deployment.name = nil
      expect { deployment.render }
        .to raise_error(Metatron::Versioning::MissingParameterError, /metadata\.name/)
    end

    it "rejects an invalid label key at render" do
      deployment.additional_labels = { "not a label!": "v" }
      expect { deployment.render }
        .to raise_error(Metatron::Versioning::InvalidParameterError,
                        /metadata\.labels.*invalid key/)
    end

    it "rejects an invalid label value at render" do
      deployment.additional_labels = { "app.kubernetes.io/part-of": "not a value!" }
      expect { deployment.render }
        .to raise_error(Metatron::Versioning::InvalidParameterError,
                        /metadata\.labels.*invalid value/)
    end

    it "rejects an invalid namespace at render" do
      deployment.namespace = "Not A Namespace!"
      expect { deployment.render }
        .to raise_error(Metatron::Versioning::InvalidParameterError, /metadata\.namespace/)
    end

    it "rejects a bogus api_version at render" do
      deployment.api_version = "apps/v9"
      expect { deployment.render }
        .to raise_error(Metatron::Versioning::UnknownVersionError,
                        %r{unsupported api_version "apps/v9"})
    end

    it "validate! returns true for a valid render" do
      expect(deployment.validate!).to be(true)
    end

    it "validate! raises for an invalid render" do
      deployment.replicas = -1
      expect { deployment.validate! }
        .to raise_error(Metatron::Versioning::InvalidParameterError, /spec\.replicas/)
    end

    it "allows matchExpressions in the selector" do
      version = Metatron::Versioning.registry.resolve(kind: "Deployment")
      resource = match_expressions_resource
      expect(version.validate!(kind: "Deployment", resource:)).to be(true)
    end

    it "renders an empty containers list by default" do
      expect(deployment.render[:spec][:template][:spec]).to eq({ containers: [] })
    end
  end
end
