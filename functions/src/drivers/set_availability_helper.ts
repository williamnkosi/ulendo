import "../config/firebase";
import { Database, getDatabase } from "firebase-admin/database";
import { getFirestore } from "firebase-admin/firestore";
import { https } from "firebase-functions/v1";
import {
  DriverAvailabilityResponse, DriverState, DriverStatusEnum, driverDetails,
} from "../types/index";

export async function setDriverAvailability(
  driverId: string,
  data: unknown,
  status: DriverStatusEnum.AVAILABLE | DriverStatusEnum.OFFLINE,
  db: Database = getDatabase(),
): Promise<DriverAvailabilityResponse> {
  if (data !== undefined && data !== null &&
    (typeof data !== "object" || Array.isArray(data) ||
      Object.keys(data).length > 0)) {
    throw new https.HttpsError("invalid-argument", "No payload expected.");
  }
  const profile = await getFirestore().collection("users").doc(driverId).get();
  const roles: unknown = profile.data()?.role;
  if (!Array.isArray(roles) || !roles.includes("driver")) {
    throw new https.HttpsError("permission-denied", "Driver account required.");
  }
  // Matching rechecks this authority inside its transaction.
  const approval = await db.ref(`driver_approvals/${driverId}`).get();
  if (status === DriverStatusEnum.AVAILABLE && approval.val() !== true) {
    throw new https.HttpsError("permission-denied",
      "Driver approval required.");
  }
  const ref = db.ref(`drivers/${driverId}`);
  const assigned = "Finish the assigned ride before changing status.";
  const missingLocation = "Publish a valid location before going online.";
  let rejection = assigned;
  const result = await ref.transaction((driver: DriverState | null) => {
    rejection = assigned;
    if (driver?.activeRideId || driver?.status === DriverStatusEnum.OFFERED ||
      driver?.status === DriverStatusEnum.BUSY) {
      return; // Abort rather than overwrite a concurrent assignment.
    }
    if (status === DriverStatusEnum.AVAILABLE) {
      rejection = missingLocation;
      // The first SDK callback can be null before server data is cached.
      // Comparing that null with the server lets the SDK retry with real data.
      if (driver === null) return null;
      if (!driverDetails(driverId, driver.identification)) {
        rejection = "Add your driver and vehicle details in Account " +
          "before going online.";
        return;
      }
      const location = driver.location;
      if (!location || typeof location.latitude !== "number" ||
        !Number.isFinite(location.latitude) ||
        Math.abs(location.latitude) > 90 ||
        typeof location.longitude !== "number" ||
        !Number.isFinite(location.longitude) ||
        Math.abs(location.longitude) > 180 ||
        typeof location.updatedAt !== "number" ||
        !Number.isFinite(location.updatedAt)) {
        return;
      }
    }
    // Preserve location, tokens, pointers, and any other driver metadata.
    return { ...driver, status };
  }, undefined, false);
  if (!result.committed || result.snapshot.val()?.status !== status) {
    throw new https.HttpsError("failed-precondition", rejection);
  }
  return { driverId, status };
}
