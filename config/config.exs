import Config

#### Basic configuration for running this extension's tests on its own. Click's real settings are in `config/bonfire_click.exs` and `Bonfire.Click.RuntimeConfig`.

config :bonfire, :repo_module, Bonfire.Common.Repo
config :phoenix, :json_library, Jason

config :bonfire_click, :otp_app, :bonfire_click
config :bonfire_common, :otp_app, :bonfire_click
config :bonfire_click, :repo_module, Bonfire.Common.Repo
config :bonfire_click, ecto_repos: [Bonfire.Common.Repo]
config :bonfire_common, :localisation_path, "priv/localisation"

import_config "bonfire_click.exs"
