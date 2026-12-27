"use strict";
const { test } = require("node:test");
const assert = require("node:assert/strict");
const Module = require("node:module");
const {
  buildRiderRideNotification,
  notifyRiderRideEvent,
} = require("../lib/rides/rider_notification_helper");
const { riderDeviceId } = require("../lib/users/register_rider_device_callable");

const marker = "b".repeat(32);
const baseRide = {
  rideId: "ride-42",
  driverId: "driver-7",
  driverDetails: {
    driverId: "driver-7",
    name: "Jane Banda",
    vehicleMake: "Toyota",
    vehicleModel: "Corolla",
    vehicleColor: "Silver",
    plate: "ABC 123",
  },
  dropoff: { latitude: -13.98, longitude: 33.79, address: "Gateway Mall" },
};

function fixture(count = 1) {
  const records = new Map();
  const snapshot = (id, value, revision) => ({
    id,
    ref: { id },
    data: () => value,
    updateTime: { revision, isEqual: (other) => revision === other.revision },
  });
  const add = (token, overrides = {}) => {
    const id = riderDeviceId(token);
    const old = records.get(id);
    records.set(
      id,
      snapshot(
        id,
        {
          uid: "rider",
          token,
          registrationId: marker,
          platform: "android",
          ...overrides,
        },
        (old?.updateTime.revision || 0) + 1,
      ),
    );
  };
  for (let i = 0; i < count; i++) add("token-" + i);
  let lookupFailure = false;
  let cleanupFailure = false;
  const db = {
    collection(name) {
      assert.equal(name, "rider_devices");
      return {
        where(field, operator, uid) {
          assert.deepEqual([field, operator, uid], ["uid", "==", "rider"]);
          return {
            async get() {
              if (lookupFailure) throw new Error("lookup failure");
              return { docs: [...records.values()] };
            },
          };
        },
      };
    },
    async runTransaction(callback) {
      if (cleanupFailure) throw new Error("cleanup failure");
      return callback({
        get: async (ref) => records.get(ref.id) || { data: () => undefined },
        delete: (ref) => records.delete(ref.id),
      });
    },
  };
  return {
    records,
    add,
    db,
    failLookup: () => (lookupFailure = true),
    failCleanup: () => (cleanupFailure = true),
  };
}

test("buildRiderRideNotification formats all five lifecycle transitions cleanly", () => {
  assert.deepEqual(buildRiderRideNotification(baseRide, "accepted"), {
    notification: {
      title: "Driver on the way",
      body: "Jane Banda is heading to your pickup.",
    },
    data: {
      type: "ride_status",
      rideId: "ride-42",
      status: "accepted",
      driverId: "driver-7",
    },
  });
  assert.deepEqual(buildRiderRideNotification(baseRide, "arrived"), {
    notification: {
      title: "Driver has arrived",
      body: "Jane Banda is waiting at your pickup location.",
    },
    data: {
      type: "ride_status",
      rideId: "ride-42",
      status: "arrived",
      driverId: "driver-7",
    },
  });
  assert.deepEqual(buildRiderRideNotification(baseRide, "in_progress"), {
    notification: {
      title: "Ride in progress",
      body: "Heading to Gateway Mall.",
    },
    data: {
      type: "ride_status",
      rideId: "ride-42",
      status: "in_progress",
      driverId: "driver-7",
    },
  });
  assert.deepEqual(buildRiderRideNotification(baseRide, "completed"), {
    notification: {
      title: "Ride completed",
      body: "Thanks for riding with Ulendo.",
    },
    data: {
      type: "ride_status",
      rideId: "ride-42",
      status: "completed",
      driverId: "driver-7",
    },
  });
  assert.deepEqual(
    buildRiderRideNotification({ rideId: "ride-42" }, "cancelled"),
    {
      notification: {
        title: "Ride cancelled",
        body: "Your ride has been cancelled.",
      },
      data: {
        type: "ride_status",
        rideId: "ride-42",
        status: "cancelled",
      },
    },
  );
  assert.deepEqual(
    buildRiderRideNotification({ rideId: "ride-42" }, "accepted").notification,
    {
      title: "Driver on the way",
      body: "Your driver is heading to your pickup.",
    },
  );
});

test("notifyRiderRideEvent batches canonical rider devices and cleans invalid tokens", async () => {
  const f = fixture(502);
  f.add("foreign", { uid: "other" });
  f.add("bad-platform", { platform: "web" });
  const calls = [];
  await notifyRiderRideEvent("rider", baseRide, "arrived", f.db, {
    async sendEachForMulticast(message) {
      calls.push(message);
      return {
        responses: message.tokens.map((token) =>
          token === "token-0" ?
            { success: false, error: { code: "messaging/registration-token-not-registered" } } :
            { success: true },
        ),
        failureCount: message.tokens.includes("token-0") ? 1 : 0,
      };
    },
  });
  assert.deepEqual(calls.map((c) => c.tokens.length), [500, 2]);
  assert.equal(calls[0].notification.title, "Driver has arrived");
  assert.equal(calls[0].data.status, "arrived");
  assert.equal(calls[0].data.rideId, "ride-42");
  assert.equal(f.records.has(riderDeviceId("token-0")), false);
  assert.equal(f.records.has(riderDeviceId("token-501")), true);
});

test("notifyRiderRideEvent preserves refreshed token and stays best effort on errors", async () => {
  const f = fixture();
  await notifyRiderRideEvent("rider", baseRide, "completed", f.db, {
    async sendEachForMulticast() {
      f.add("token-0", { registrationId: "c".repeat(32) });
      return {
        responses: [{ error: { code: "messaging/invalid-registration-token" } }],
        failureCount: 1,
      };
    },
  });
  assert.equal(f.records.size, 1);

  f.failLookup();
  await notifyRiderRideEvent("rider", baseRide, "cancelled", f.db, {
    async sendEachForMulticast() {
      throw new Error("should not send");
    },
  });
});

test("ride lifecycle helpers notify riders once per transition and skip idempotent retries", async () => {
  const sent = [];
  const state = {
    active_rides: {
      "ride-1": {
        rideId: "ride-1",
        riderId: "rider-1",
        driverId: "driver-1",
        status: "offered",
        createdAt: Date.now(),
        offerExpiresAt: Date.now() + 20_000,
        pickup: { latitude: 0, longitude: 0, address: "Pickup" },
        dropoff: { latitude: 1, longitude: 1, address: "Gateway Mall" },
        driverDetails: {
          driverId: "driver-1",
          name: "Jane Banda",
          vehicleMake: "Toyota",
          vehicleModel: "Corolla",
          vehicleColor: "Silver",
          plate: "ABC 123",
        },
      },
      "ride-2": {
        rideId: "ride-2",
        riderId: "rider-1",
        driverId: "driver-2",
        status: "accepted",
        createdAt: Date.now(),
        acceptedAt: Date.now(),
        pickup: { latitude: 0, longitude: 0, address: "Pickup 2" },
        dropoff: { latitude: 1, longitude: 1, address: "Dropoff 2" },
      },
    },
    drivers: {
      "driver-1": { status: "offered", activeRideId: "ride-1" },
      "driver-2": { status: "busy", activeRideId: "ride-2" },
    },
    riderState: {
      "rider-1": { activeRideId: "ride-1" },
    },
    driver_presence: {
      "driver-1": {
        lastSeenAt: Date.now(),
        connections: { s1: { connectedAt: Date.now(), heartbeatAt: Date.now() } },
      },
    },
  };
  const history = {};
  const db = {
    ref() {
      return {
        async transaction(change) {
          const next = change(structuredClone(state));
          if (next !== undefined) {
            for (const key of Object.keys(state)) delete state[key];
            Object.assign(state, next);
          }
          return { committed: next !== undefined, snapshot: { val: () => state } };
        },
      };
    },
  };

  const original = Module._load;
  const targets = [
    "../lib/rides/transition_ride_helper",
    "../lib/rides/completion_helper",
    "../lib/rides/end_ride_helper",
  ];
  for (const target of targets) delete require.cache[require.resolve(target)];

  Module._load = function(id, ...args) {
    if (id === "firebase-admin/database") return { getDatabase: () => db };
    if (id === "firebase-admin/firestore") {
      return {
        getFirestore: () => ({
          collection: () => ({
            doc: (docId) => ({
              async create(value) {
                history[docId] = value;
              },
              async get() {
                return { exists: !!history[docId], data: () => history[docId] };
              },
            }),
          }),
        }),
      };
    }
    if (id === "./rider_notification_helper") {
      return {
        async notifyRiderRideEvent(uid, ride, status) {
          sent.push({ uid, rideId: ride.rideId, status });
        },
      };
    }
    return original.call(this, id, ...args);
  };

  try {
    const { transitionRide } = require("../lib/rides/transition_ride_helper");
    const { cancelRide } = require("../lib/rides/end_ride_helper");

    await transitionRide("driver-1", "ride-1", "offered", "accepted", "acceptedAt");
    // Idempotent retry must not send a second notification.
    await transitionRide("driver-1", "ride-1", "offered", "accepted", "acceptedAt");
    await transitionRide("driver-1", "ride-1", "accepted", "arrived", "arrivedAt");
    await transitionRide("driver-1", "ride-1", "arrived", "in_progress", "startedAt");
    await transitionRide("driver-1", "ride-1", "in_progress", "completed", "completedAt");
    // Retry after completion must not send another notification.
    await transitionRide("driver-1", "ride-1", "in_progress", "completed", "completedAt");

    await cancelRide("rider-1", "ride-2", db);
    // Idempotent cancel retry must not send another notification.
    await cancelRide("rider-1", "ride-2", db);

    assert.deepEqual(sent, [
      { uid: "rider-1", rideId: "ride-1", status: "accepted" },
      { uid: "rider-1", rideId: "ride-1", status: "arrived" },
      { uid: "rider-1", rideId: "ride-1", status: "in_progress" },
      { uid: "rider-1", rideId: "ride-1", status: "completed" },
      { uid: "rider-1", rideId: "ride-2", status: "cancelled" },
    ]);
  } finally {
    Module._load = original;
    for (const target of targets) delete require.cache[require.resolve(target)];
  }
});
