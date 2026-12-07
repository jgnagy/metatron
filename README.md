# Metatron

Metatron is a Ruby library for creating [Metacontroller](https://metacontroller.github.io/metacontroller/)-based custom Kubernetes controllers.

The intention is to make it as easy as possible to use Ruby to manage [custom resources](https://kubernetes.io/docs/concepts/api-extension/custom-resources/) within your Kubernetes infrastructure. No Golang required! Use simple, Rack-based controllers to provide the logic for your custom resources. Metatron templates provide most Kubernetes boilerplate code for you, so you can focus on the logic that enables your custom resources to do what you need them to do.

For more information, see the [Metatron Wiki on GitHub](https://github.com/jgnagy/metatron/wiki)!

Metatron requires Ruby 3.4 or newer. Development and releases target Ruby
4.0.10, pinned in `.ruby-version`.

For help on how to get started, take a look at the [User Guide](https://github.com/jgnagy/metatron/wiki/User-Guide) in the Wiki!

## Security

Metatron controllers are HTTP endpoints. By default they answer any request that
looks like a Metacontroller sync request, which means any pod that can reach the
webhook port can drive your controller — and in controllers that re-render
existing child `Secrets`, can read credentials.

Metatron ships two opt-in middleware for the two things that matter most:

```ruby
use Metatron::Middleware::BodyLimit # rejects bodies over 1 MiB with a 413
use Metatron::Middleware::Auth      # requires the Bearer token shared with Metacontroller
```

Both are configurable: `METATRON_AUTH_SECRET` (leave it unset and the auth
middleware stays inert) and `METATRON_MAX_REQUEST_BODY_BYTES` (1 MiB by default,
which is generous for sync payloads). See the
[User Guide](https://github.com/jgnagy/metatron/wiki/User-Guide#securing-the-webhook-endpoint)
for the full setup, including the `webhook.authorization.secretRef` half of the
handshake on the Metacontroller side.

Errors raised inside `sync`, `customize`, or `finalize` are caught and returned
as generic JSON `500` problem documents, with the details written to
`Metatron.logger`. Do not add `Rack::ShowExceptions` to a production stack.

## ETags

If a controller implements `calculate_sync_etag` or
`calculate_customize_etag`, enable ETag handling on the Metacontroller webhook
(`etag.enabled: true`). Metatron answers a matching `If-None-Match` request
with `304 Not Modified`, which Metacontroller uses to replay its cached
response instead of re-rendering unchanged children.

## Validation

Migrated templates validate their rendered resources by default. Invalid
manifests raise errors that inherit from `ArgumentError` (for example,
`Metatron::Versioning::InvalidParameterError`). Validation applies only
to migrated templates.

Disable validation at the narrowest level that fits:

```ruby
# One render
deployment.render(validate: false)

# One template class, and its subclasses
Metatron::Templates::Deployment.validate = false

# Every migrated template
Metatron::Template.validate = false
```

A class without its own setting follows the nearest ancestor that defines
one, so the global switch covers every template and a per-class switch
covers just that class and its subclasses. `render(validate: true)` forces
validation for a single call even when the class-level setting is off, and
`render(validate: nil)` follows the class setting (the default). `validate!`
is always an explicit request and always validates, regardless of either
switch.

This is a breaking change: manifests that were previously invalid now
raise at render time.

## Development

Unit tests run without any cluster dependencies:

```sh
bundle exec rake spec
```

The cluster-backed integration suite runs Metatron against a real
Metacontroller installation in a throwaway [k3d](https://k3d.io/) cluster. It
requires Docker, `k3d`, and `kubectl`:

```sh
bundle exec rake integration
```

See the [Contributing Guide](CONTRIBUTING.md#integration-testing) for version
overrides and debugging options.

## Contributing

If you're interested in contributing to Metatron, please see the [Contributing Guide](CONTRIBUTING.md) in the repository! Be sure to check out the [Code of Conduct](CODE_OF_CONDUCT.md) as well!
