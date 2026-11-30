"use strict";
const test = require("node:test");
const assert = require("node:assert/strict");
const Module = require("node:module");

test("driver self-enrollment creates approval, retries safely and cannot undo revocation", async () => {
  let profile;
  let approved;
  let revokeAtCommit = false;
  const original = Module._load;
  Module._load = function(id, ...args) {
    if (id === "firebase-admin/firestore") {
      return { getFirestore: () => ({
        doc: (path) => {
          assert.equal(path, "users/driver"); return path;
        },
        async runTransaction(change) {
          await change({
            get: async () => ({ exists: !!profile, data: () => profile }),
            create: (ref, data) => {
              profile = data;
            },
            update: (ref, data) => {
              profile = { ...profile, ...data };
            },
          });
        },
      }) };
    }
    if (id === "firebase-admin/database") {
      return { getDatabase: () => ({ ref: (path) => {
        assert.equal(path, "driver_approvals/driver");
        return { async transaction(change) {
          if (revokeAtCommit) approved = false;
          const next = change(approved ?? null);
          if (next !== undefined) approved = next;
          return { committed: next !== undefined };
        } };
      } }) };
    }
    return original.call(this, id, ...args);
  };
  try {
    const { registerDriverFunction } = require("../lib/users/register_driver_callable");
    const context = { auth: { uid: "driver", token: { email: "driver@example.test" } } };
    await assert.rejects(registerDriverFunction.run({}, {}), (e) => e.code === "unauthenticated");
    await assert.rejects(registerDriverFunction.run({ uid: "victim" }, context), (e) => e.code === "invalid-argument");
    await registerDriverFunction.run({}, context);
    assert.deepEqual(profile.role, ["driver"]);
    assert.equal(profile.driverApprovalStatus, "approved");
    assert.equal(approved, true);
    profile.firstName = "Preserved";
    await registerDriverFunction.run({}, context);
    assert.deepEqual(profile.role, ["driver"]);
    assert.equal(profile.firstName, "Preserved");
    // A lost cross-database write can be resumed on the next login.
    approved = undefined;
    await registerDriverFunction.run({}, context);
    assert.equal(approved, true);
    revokeAtCommit = true;
    await assert.rejects(registerDriverFunction.run({}, context), (e) => e.code === "permission-denied");
    assert.equal(approved, false);
    profile.driverApprovalStatus = "revoked";
    await assert.rejects(registerDriverFunction.run({}, context), (e) => e.code === "permission-denied");
    assert.equal(approved, false);
  } finally {
    Module._load = original;
  }
});
