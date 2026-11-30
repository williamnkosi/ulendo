"use strict";
const test = require("node:test");
const assert = require("node:assert/strict");
const { enrollmentFields } = require("../lib/users/driver_enrollment_helper");
const { submitDriverEnrollment } = require("../lib/users/register_driver_callable");
const fields = {
  firstName: "Jane", lastName: "Doe", phoneNumber: "+265991234567",
  vehicleMake: "Toyota", vehicleModel: "Vitz", vehicleYear: "2020",
  vehicleColor: "Blue", plate: "ABC123",
};

function stores() {
  const docs = new Map();
  const records = new Map();
  let failApproval = false;
  const firestore = {
    doc: (path) => ({ path, update: async (value) => docs.set(path, { ...docs.get(path), ...value }) }),
    runTransaction: async (run) => {
      const writes = [];
      await run({
        get: async (ref) => ({ exists: docs.has(ref.path), data: () => docs.get(ref.path) }),
        set: (ref, value, options) => writes.push([ref.path, options?.merge ? { ...docs.get(ref.path), ...value } : value]),
      });
      for (const [path, value] of writes) docs.set(path, value);
    },
  };
  const database = { ref: (path) => ({ transaction: async (change) => {
    if (path.startsWith("driver_approvals") && failApproval) throw new Error("network");
    const next = change(records.get(path) ?? null);
    if (next === undefined) return { committed: false };
    records.set(path, next);
    return { committed: true };
  } }) };
  return { docs, records, firestore, database, fail: (value) => {
    failApproval = value;
  } };
}

test("validates phone, year, missing data and authority injection before writing", async () => {
  for (const invalid of [null, {}, { ...fields, role: ["driver"] },
    { ...fields, vehicleYear: "1800" }, { ...fields, phoneNumber: "abc" }]) {
    const store = stores();
    await assert.rejects(submitDriverEnrollment("u", "u@test.dev", invalid, store.firestore, store.database));
    assert.equal(store.docs.size, 0);
    assert.equal(store.records.size, 0);
  }
  assert.deepEqual(enrollmentFields({ firstName: " Ja " }, false), { firstName: "Ja" });
});

test("new driver submission saves personal data, vehicle and both approvals; retry is safe", async () => {
  const store = stores();
  for (let i = 0; i < 2; i++) {
    assert.deepEqual(await submitDriverEnrollment("u", "u@test.dev", fields, store.firestore, store.database), { enrolled: true });
  }
  assert.deepEqual(store.docs.get("users/u").role, ["driver"]);
  assert.equal(store.docs.get("users/u").driverApprovalStatus, "approved");
  assert.equal(store.docs.get("users/u").phoneNumber, fields.phoneNumber);
  assert.equal(store.records.get("driver_approvals/u"), true);
  assert.equal(store.records.get("drivers/u").identification.name, "Jane Doe");
  assert.equal(store.docs.get("driver_enrollments/u").fields.vehicleYear, "2020");
  assert.equal(store.docs.get("driver_enrollments/u").completed, true);
});

test("partial failure does not mark enrollment complete and retry repairs authority", async () => {
  const store = stores();
  store.fail(true);
  await assert.rejects(submitDriverEnrollment("u", "u@test.dev", fields, store.firestore, store.database));
  assert.equal(store.docs.get("driver_enrollments/u").completed, false);
  store.fail(false);
  await submitDriverEnrollment("u", "u@test.dev", fields, store.firestore, store.database);
  assert.equal(store.docs.get("driver_enrollments/u").completed, true);
  assert.equal(store.records.get("driver_approvals/u"), true);
});

test("preserves rider role, profile edits and unrelated driver metadata", async () => {
  const store = stores();
  store.docs.set("users/u", { role: ["rider"], profileImageUrl: "avatar" });
  store.records.set("drivers/u", { status: "offline", fcmToken: "keep" });
  await submitDriverEnrollment("u", "u@test.dev", fields, store.firestore, store.database);
  assert.deepEqual(store.docs.get("users/u").role, ["rider", "driver"]);
  assert.equal(store.docs.get("users/u").profileImageUrl, "avatar");
  assert.equal(store.records.get("drivers/u").fcmToken, "keep");
  assert.equal(store.records.get("drivers/u").status, "offline");
});

test("revocations and active rides cannot be overwritten by enrollment", async () => {
  for (const mode of ["profile", "authority", "ride"]) {
    const store = stores();
    if (mode === "profile") store.docs.set("users/u", { driverApprovalStatus: "revoked" });
    if (mode === "authority") store.records.set("driver_approvals/u", false);
    if (mode === "ride") store.records.set("drivers/u", { activeRideId: "ride", status: "busy" });
    await assert.rejects(submitDriverEnrollment("u", "u@test.dev", fields, store.firestore, store.database));
    assert.notEqual(store.docs.get("driver_enrollments/u")?.completed, true);
    if (mode === "authority") assert.equal(store.records.get("driver_approvals/u"), false);
    if (mode === "ride") assert.equal(store.records.get("drivers/u").activeRideId, "ride");
  }
});
