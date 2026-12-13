Code.eval_file("mess.exs", if(File.exists?("../../lib/mix/mess.exs"), do: "../../lib/mix/"))

defmodule Bonfire.Click.MixProject do
  use Mix.Project

  def project do
    if System.get_env("AS_UMBRELLA") == "1" do
      [
        build_path: "../../_build",
        config_path: "../../config/config.exs",
        deps_path: "../../deps",
        lockfile: "../../mix.lock"
      ]
    else
      []
    end ++
      [
        app: :bonfire_click,
        version: "0.0.1",
        elixir: "~> 1.10",
        elixirc_paths: elixirc_paths(Mix.env()),
        compilers: Mix.compilers() ++ [:surface],
        start_permanent: Mix.env() == :prod,
        aliases: aliases(),
        deps:
          Mess.deps([
            {:floki, ">= 0.0.0", only: [:dev, :test]}
          ])
      ]
  end

  def application, do: [extra_applications: [:logger]]

  defp elixirc_paths(:test), do: ["lib", "test/support"]
  defp elixirc_paths(_), do: ["lib"]

  defp aliases do
    [
      "hex.setup": ["local.hex --force"],
      "rebar.setup": ["local.rebar --force"],
      setup: ["hex.setup", "rebar.setup", "deps.get", "ecto.setup"],
      updates: ["deps.get", "ecto.migrate"],
      "ecto.setup": ["ecto.create", "ecto.migrate"],
      "ecto.reset": ["ecto.drop", "ecto.setup"],
      test: ["ecto.create --quiet", "ecto.migrate --quiet", "test"]
    ]
  end
end
