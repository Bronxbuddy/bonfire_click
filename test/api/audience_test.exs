defmodule Bonfire.Click.API.AudienceTest do
  use ExUnit.Case, async: true
  alias Bonfire.Click.API.Audience

  @mine MapSet.new(["clique1"])

  test "public is only ever public when picked" do
    assert {:ok, a} = Audience.cast(%{"kind" => "public"}, @mine)
    assert Audience.boundary_opts(a)[:boundary] == "public"
  end

  test "every other choice uses the mentions boundary, never public" do
    for audience <- [
          %{"kind" => "invite", "personIds" => ["p1"]},
          %{"kind" => "clique", "cliqueId" => "clique1"},
          %{"kind" => "ring", "ring" => "closest"},
          %{"kind" => "ring", "ring" => "friends"}
        ] do
      {:ok, a} = Audience.cast(audience, @mine)
      opts = Audience.boundary_opts(a, %{"closest" => "c", "friends" => "f"})
      assert opts[:boundary] == "mentions"
      assert opts[:membership] == "invite_only"
    end
  end

  test "an empty invite list is refused rather than widened" do
    assert {:error, _} = Audience.cast(%{"kind" => "invite", "personIds" => []}, @mine)
  end

  test "someone else's clique is refused" do
    assert {:error, _} = Audience.cast(%{"kind" => "clique", "cliqueId" => "theirs"}, @mine)
  end

  test "an unknown audience is refused" do
    assert {:error, _} = Audience.cast(%{"kind" => "everyone"}, @mine)
    assert {:error, _} = Audience.cast(nil, @mine)
  end

  test "Friends reaches Closest too, Closest only Closest" do
    rings = %{"closest" => "c", "friends" => "f"}
    assert Audience.boundary_opts(%{"kind" => "ring", "ring" => "friends"}, rings)[:to_circles] == ["f", "c"]
    assert Audience.boundary_opts(%{"kind" => "ring", "ring" => "closest"}, rings)[:to_circles] == ["c"]
  end
end
