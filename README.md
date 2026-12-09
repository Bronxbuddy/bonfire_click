# bonfire_click

A Bonfire extension with Click's own features. Everything Click adds beyond stock Bonfire goes here, so Bonfire itself stays untouched and easy to update.

Planned, in build order:

1. **Hangout, Plan, Event** creation flow with info cards
2. **Hangouts** with an availability grid (like LettuceMeet) and, later, calendar free/busy
3. **Guest list puzzle**, with plus-ones branching off
4. **Rings** (concentric personal circles) and **clique types** (Crew, Community, Organisation, Family, Neighbourhood)
5. **Photo album links** (Google Drive, OneDrive, Dropbox, MEGA, Proton Drive)
6. **Getting there together** with Belgian train data (iRail / NMBS). The train part is built: see below.

The specs are in the Click project docs. This extension is built into the Click image by the [`click`](https://github.com/Bronxbuddy/click) repo.

License: AGPL-3.0.

## Getting there by train

Guests who said "I'm in" to a plan can share the Belgian train they take, see who is on the same train, and its live delays, at `/plans/<plan id>/getting-there`. Each person picks who sees their train: only themselves (the default) or the other guests who are going. Picks are deleted two days after the train's date.

**Commutes** work the same way without a plan, at `/trains` ("My trains"): someone adds "Friday, Leuven to Lommel, after 16:00", picks the train, and shares it with some of their own circles, so friends going the same way can tap "Take this train too". It is never on the home feed and sends no notifications.

It is **off by default**. To turn it on, an admin opens the instance settings and switches on **Getting there by train**, or sets `CLICK_TRAINS=true` in the server's environment.

Train data comes from the free [iRail API](https://docs.irail.be). There is nothing to install or schedule: answers are cached (a minute for live times) and nothing runs in the background. The code is in `lib/trains/`; if iRail changes how it answers, `lib/trains/irail/parse.ex` and its tests (with saved answers in `test/support/irail_fixtures.ex`) are what to update.
