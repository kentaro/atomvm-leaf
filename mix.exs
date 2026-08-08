defmodule Leaf.MixProject do
  use Mix.Project

  def project do
    [
      app: :atomvm_leaf,
      version: "0.1.0",
      elixir: "~> 1.15",
      start_permanent: Mix.env() == :prod,
      deps: deps(),
      atomvm: [
        start: Leaf,
        flash_offset: 0x250000
      ]
    ]
  end

  def application do
    [
      extra_applications: []
    ]
  end

  defp deps do
    [
      {:exatomvm, github: "atomvm/exatomvm", runtime: false},
      {:atomvm_ztl, path: "../atomvm_ztl"}
    ]
  end
end
