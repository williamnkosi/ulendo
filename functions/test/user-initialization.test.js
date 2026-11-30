"use strict";
const test = require("node:test");
const assert = require("node:assert/strict");
const Module = require("node:module");

test("Auth initialization creates defaults once and preserves approved or edited profiles", async () => {
  let saved;
  const original = Module._load;
  Module._load = function(id, ...args) {
    if (id === "firebase-admin/firestore") {
      return { getFirestore: () => ({
        collection: () => ({ doc: () => "profile" }),
        async runTransaction(change) {
          await change({
            get: async () => ({ exists: saved !== undefined }),
            create: (ref, data) => {
              assert.equal(ref, "profile");
              saved = data;
            },
          });
        },
      }) };
    }
    return original.call(this, id, ...args);
  };
  try {
    const { onUserCreatedFunction } = require("../lib/users/on_user_created_trigger");
    const account = { uid: "driver", email: "synthetic@example.test" };
    await onUserCreatedFunction.run(account);
    assert.deepEqual(saved.role, []);
    assert.equal(saved.driverApprovalStatus, "pending");
    saved = { ...saved, firstName: "Edited", role: ["driver"], driverApprovalStatus: "approved" };
    const approved = structuredClone(saved);
    await onUserCreatedFunction.run(account);
    assert.deepEqual(saved, approved);
  } finally {
    Module._load = original;
  }
});
