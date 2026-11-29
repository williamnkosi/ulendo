"use strict";
const test = require("node:test");
const assert = require("node:assert/strict");
const {
  hasLiveConnection, isRecent, disconnectedBeyondGrace, expireDisconnectedDrivers,
  HEARTBEAT_MAX_AGE_MS, LOCATION_MAX_AGE_MS, OFFLINE_GRACE_MS,
} = require("../lib/drivers/connection_health_helper");

const now = 1_000_000;
const live = (at = now) => ({ lastSeenAt: at, connections: { one: { connectedAt: at, heartbeatAt: at } } });

test("freshness rejects missing, stale, nonnumeric, and far-future samples", () => {
  assert.equal(hasLiveConnection(live(), now), true);
  for (const at of [undefined, null, "fresh", NaN, Infinity, -1, now - HEARTBEAT_MAX_AGE_MS - 1, now + 60_000]) {
    const presence = live();
    presence.connections.one.heartbeatAt = at;
    assert.equal(hasLiveConnection(presence, now), false, String(at));
    assert.equal(isRecent(at, now, LOCATION_MAX_AGE_MS), false);
  }
  assert.equal(hasLiveConnection(undefined, now), false);
  assert.equal(hasLiveConnection({ lastSeenAt: now }, now), false);
  assert.equal(hasLiveConnection(live(now - HEARTBEAT_MAX_AGE_MS), now), true);
});

test("a healthy second connection survives an old connection's disconnect", () => {
  const presence = live(now - 100_000);
  presence.connections.two = { connectedAt: now, heartbeatAt: now };
  assert.equal(hasLiveConnection(presence, now), true);
  delete presence.connections.one;
  assert.equal(disconnectedBeyondGrace(presence, now + 10), false);
});

test("explicit disconnect and heartbeat suspension honor their grace boundaries", () => {
  const disconnected = { lastSeenAt: now };
  assert.equal(disconnectedBeyondGrace(disconnected, now + OFFLINE_GRACE_MS - 1), false);
  assert.equal(disconnectedBeyondGrace(disconnected, now + OFFLINE_GRACE_MS), true);
  assert.equal(disconnectedBeyondGrace(live(), now + HEARTBEAT_MAX_AGE_MS + OFFLINE_GRACE_MS - 1), false);
  assert.equal(disconnectedBeyondGrace(live(), now + HEARTBEAT_MAX_AGE_MS + OFFLINE_GRACE_MS), true);
});

test("cleanup rechecks reconnects and never clears assigned/offered/busy drivers", async () => {
  const state = {
    drivers: {
      expired: { status: "available", metadata: "keep" },
      reconnect: { status: "available" },
      assigned: { status: "available", activeRideId: "ride" },
      offered: { status: "offered", activeRideId: "offer" },
      busy: { status: "busy", activeRideId: "active" },
      grace: { status: "available" },
    },
    driver_presence: { grace: { lastSeenAt: now - 1 } },
    active_rides: { active: { status: "in_progress", driverId: "busy" } },
  };
  const db = { ref(path = "") {
    if (path === "drivers") {
      return { orderByChild: () => ({ equalTo: () => ({
        get: async () => ({ val: () => state.drivers }),
      }) }) };
    }
    return { async transaction(change) {
      // Simulate a reconnect after candidate discovery, and a callback retry.
      change(null);
      change(structuredClone(state));
      state.driver_presence.reconnect = live();
      Object.assign(state, change(structuredClone(state)));
    } };
  } };
  await expireDisconnectedDrivers(db, () => now);
  assert.deepEqual(state.drivers.expired, { status: "offline", metadata: "keep" });
  assert.equal(state.drivers.reconnect.status, "available");
  assert.equal(state.drivers.grace.status, "available");
  assert.equal(state.drivers.assigned.activeRideId, "ride");
  assert.equal(state.drivers.offered.status, "offered");
  assert.equal(state.drivers.busy.status, "busy");
  assert.deepEqual(state.active_rides.active, { status: "in_progress", driverId: "busy" });
});
