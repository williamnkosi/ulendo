import "../config/firebase";
import { Database, getDatabase } from "firebase-admin/database";
import { Firestore, getFirestore } from "firebase-admin/firestore";
import { https } from "firebase-functions/v1";
import { requireUid } from "../shared/validation_helper";
import { enrollmentFields } from "./driver_enrollment_helper";

export const registerDriverFunction = https.onCall(async (data, context) => {
  const uid = requireUid(context);
  if (data?.accountUid !== uid) {
    throw new https.HttpsError("unauthenticated",
      "Account changed. Sign in again.");
  }
  return submitDriverEnrollment(uid,
    context.auth?.token.email ?? "", data.fields);
});

export async function submitDriverEnrollment(
  uid: string, email: string, input: unknown,
  db: Firestore = getFirestore(), rtdb: Database = getDatabase(),
) {
  const fields = enrollmentFields(input, true);
  const profile = db.doc(`users/${uid}`);
  const registration = db.doc(`driver_enrollments/${uid}`);
  const now = new Date();
  await db.runTransaction(async (transaction) => {
    const snapshot = await transaction.get(profile);
    const existing = snapshot.data();
    if (["revoked", "rejected"].includes(existing?.driverApprovalStatus)) {
      throw new https.HttpsError("permission-denied",
        "Driver access unavailable.");
    }
    const role = Array.isArray(existing?.role) ? existing.role : [];
    transaction.set(profile, {
      ...(!snapshot.exists ? {
        uid, email, profileImageUrl: "",
        createdAt: now,
      } : {}),
      firstName: fields.firstName, lastName: fields.lastName,
      phoneNumber: fields.phoneNumber, updatedAt: now,
      role: [...new Set([...role, "driver"])],
      driverApprovalStatus: "approved",
    }, { merge: true });
    transaction.set(registration,
      { fields, step: 2, completed: false, updatedAt: now });
  });
  const identification = {
    name: `${fields.firstName} ${fields.lastName}`,
    vehicleMake: fields.vehicleMake, vehicleModel: fields.vehicleModel,
    vehicleColor: fields.vehicleColor, plate: fields.plate,
  };
  const driver = await rtdb.ref(`drivers/${uid}`).transaction((current) => {
    if (current?.activeRideId ||
      ["offered", "busy"].includes(current?.status)) return;
    return { ...current, identification };
  }, undefined, false);
  if (!driver.committed) {
    throw new https.HttpsError("failed-precondition",
      "Finish your assigned ride before submitting registration.");
  }
  const approval = await rtdb.ref(`driver_approvals/${uid}`)
    .transaction((current) => current === false ? undefined : true,
      undefined, false);
  if (!approval.committed) {
    throw new https.HttpsError("permission-denied",
      "Driver access was revoked.");
  }
  // Written last; a retry safely repeats writes after a partial failure.
  await registration.update({ completed: true, submittedAt: now });
  return { enrolled: true };
}

export const getDriverEnrollmentFunction = https.onCall(
  async (data, context) => {
    const uid = requireUid(context);
    if (data?.accountUid !== uid) {
      throw new https.HttpsError("unauthenticated",
        "Account changed. Sign in again.");
    }
    const [profile, registration, driver, approval] = await Promise.all([
      getFirestore().doc(`users/${uid}`).get(),
      getFirestore().doc(`driver_enrollments/${uid}`).get(),
      getDatabase().ref(`drivers/${uid}`).get(),
      getDatabase().ref(`driver_approvals/${uid}`).get(),
    ]);
    const user = profile.data();
    const draft = registration.data();
    const identity = driver.val()?.identification ?? {};
    return {
      fields: {
        firstName: user?.firstName ?? "", lastName: user?.lastName ?? "",
        phoneNumber: user?.phoneNumber ?? "",
        vehicleMake: identity.vehicleMake ?? "",
        vehicleModel: identity.vehicleModel ?? "",
        vehicleColor: identity.vehicleColor ?? "",
        plate: identity.plate ?? "", vehicleYear: "", ...draft?.fields,
      },
      step: draft?.step ?? 0,
      hasActiveRide: Boolean(driver.val()?.activeRideId),
      needsOffline: (Array.isArray(user?.role) &&
        user.role.includes("driver")) ||
      ["available", "offered", "busy"].includes(driver.val()?.status),
      enrolled: draft?.completed === true && approval.val() === true &&
      user?.driverApprovalStatus === "approved" &&
      Array.isArray(user?.role) && user.role.includes("driver"),
    };
  });

export const saveDriverEnrollmentDraftFunction = https.onCall(
  async (data, context) => {
    const uid = requireUid(context);
    if (data?.accountUid !== uid) {
      throw new https.HttpsError("unauthenticated",
        "Account changed. Sign in again.");
    }
    if (!data ||
      Object.keys(data).some((key) =>
        !["accountUid", "fields", "step"].includes(key)) ||
    !Number.isInteger(data.step) || data.step < 0 || data.step > 2) {
      throw new https.HttpsError("invalid-argument", "Invalid draft.");
    }
    const fields = enrollmentFields(data.fields, false);
    const ref = getFirestore().doc(`driver_enrollments/${uid}`);
    await getFirestore().runTransaction(async (transaction) => {
      if ((await transaction.get(ref)).data()?.completed === true) return;
      transaction.set(ref,
        { fields, step: data.step, completed: false, updatedAt: new Date() });
    });
    return { saved: true };
  });
