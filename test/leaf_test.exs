defmodule LeafTest do
  use ExUnit.Case
  doctest Leaf

  test "greets the world" do
    assert Leaf.hello() == :world
  end
end
