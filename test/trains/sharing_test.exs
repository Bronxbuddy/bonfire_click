defmodule Bonfire.Click.Trains.SharingTest do
  use ExUnit.Case, async: true

  alias Bonfire.Click.Trains.Sharing

  @dep ~U[2026-12-09 17:04:00Z]

  defp trip(user, visibility, attrs \\ []) do
    Map.merge(
      %{
        user_id: user,
        visibility: visibility,
        event_id: "plan",
        vehicle_id: "BE.NMBS.IC2412",
        vehicle_name: "IC 2412",
        service_date: ~D[2026-12-09],
        departs_at: @dep
      },
      Map.new(attrs)
    )
  end

  defp context(viewer, going \\ ["anna", "tom"], host \\ "host"),
    do: %{viewer_id: viewer, host_id: host, going_ids: MapSet.new(going)}

  test "the default is the narrowest choice" do
    assert Sharing.default_visibility() == "only_me"
  end

  test "a person always sees their own pick" do
    assert Sharing.visible?(trip("anna", "only_me"), context("anna"))
    assert Sharing.visible?(trip("maybe_person", "only_me"), context("maybe_person"))
  end

  test "an only-me pick is seen by nobody else, not even the host" do
    refute Sharing.visible?(trip("anna", "only_me"), context("tom"))
    refute Sharing.visible?(trip("anna", "only_me"), context("host"))
  end

  test "a shared pick is seen by guests who are going and by the host" do
    assert Sharing.visible?(trip("anna", "going"), context("tom"))
    assert Sharing.visible?(trip("anna", "going"), context("host"))
  end

  test "a shared pick is not seen by people who are not going" do
    refute Sharing.visible?(trip("anna", "going"), context("stranger"))
    refute Sharing.visible?(trip("anna", "going"), context(nil))
  end

  test "a shared pick disappears when its owner is no longer going" do
    refute Sharing.visible?(trip("anna", "going"), context("tom", ["tom"]))
  end

  test "the host's own shared pick is seen by guests" do
    assert Sharing.visible?(trip("host", "going"), context("tom"))
  end

  test "an unknown visibility is treated as private" do
    refute Sharing.visible?(trip("anna", "public"), context("tom"))
  end

  describe "commutes" do
    defp commute(user, visibility, circles),
      do: trip(user, visibility, event_id: nil, circle_ids: circles)

    defp in_circles(viewer, circles), do: %{viewer_id: viewer, member_of: MapSet.new(circles)}

    test "a commute shared with circles is seen by people in one of them" do
      assert Sharing.visible?(commute("lotte", "circles", ["lommel", "housemates"]), in_circles("jens", ["lommel"]))
    end

    test "not by people outside those circles, or once removed from them" do
      refute Sharing.visible?(commute("lotte", "circles", ["lommel"]), in_circles("jens", ["work"]))
      refute Sharing.visible?(commute("lotte", "circles", ["lommel"]), in_circles("jens", []))
      refute Sharing.visible?(commute("lotte", "circles", ["lommel"]), in_circles(nil, ["lommel"]))
    end

    test "an only-me commute is seen by its owner alone" do
      refute Sharing.visible?(commute("lotte", "only_me", []), in_circles("jens", ["lommel"]))
      assert Sharing.visible?(commute("lotte", "only_me", []), in_circles("lotte", []))
    end

    test "circles never open a plan's train, and going never opens a commute" do
      refute Sharing.visible?(trip("lotte", "circles", circle_ids: ["lommel"]), in_circles("jens", ["lommel"]))
      refute Sharing.visible?(commute("lotte", "going", []), context("tom"))
    end

    test "the choices for a commute" do
      assert Sharing.visibilities(:commute) == ["only_me", "circles"]
    end
  end

  test "groups picks by train and day, soonest first, the viewer first" do
    picks = [
      trip("tom", "going", departs_at: DateTime.add(@dep, -1200)),
      trip("anna", "going"),
      trip("lea", "going", vehicle_id: "BE.NMBS.IC1532", vehicle_name: "IC 1532", departs_at: DateTime.add(@dep, -3600)),
      trip("anna", "going", service_date: ~D[2026-12-10], departs_at: DateTime.add(@dep, 86400))
    ]

    assert [early, main, next_day] = Sharing.by_train(picks, "anna")
    assert early.vehicle_name == "IC 1532"
    assert main.vehicle_id == "BE.NMBS.IC2412" and main.service_date == ~D[2026-12-09]
    assert Enum.map(main.trips, & &1.user_id) == ["anna", "tom"]
    assert main.departs_at == DateTime.add(@dep, -1200)
    assert next_day.service_date == ~D[2026-12-10]
  end
end
