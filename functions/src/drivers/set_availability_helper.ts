import "../config/firebase";
import { getDatabase } from "firebase-admin/database";
import { getFirestore } from "firebase-admin/firestore";
import { https } from "firebase-functions/v1";
import {
  DriverAvailabilityResponse, DriverState, DriverStatusEnum,
} from "../types/index";

export async function setDriverAvailability(
  driverId: string,
  data: unknown,
  status: DriverStatusEnum.AVAILABLE | DriverStatusEnum.OFFLINE,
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
  const ref = getDatabase().ref(`drivers/${driverId}`);
  const snapshot = await ref.get();
  const driver = snapshot.val() as DriverState | null;
  if (driver?.activeRideId || driver?.status === DriverStatusEnum.OFFERED ||
    driver?.status === DriverStatusEnum.BUSY) {
    throw new https.HttpsError(
      "failed-precondition", "Finish the assigned ride before changing status.",
    );
  }
  if (status === DriverStatusEnum.AVAILABLE) {
    const location = driver?.location;
    if (!location || typeof location.latitude !== "number" ||
      !Number.isFinite(location.latitude) || Math.abs(location.latitude) > 90 ||
      typeof location.longitude !== "number" ||
      !Number.isFinite(location.longitude) ||
      Math.abs(location.longitude) > 180 ||
      typeof location.updatedAt !== "number" ||
      !Number.isFinite(location.updatedAt)) {
      throw new https.HttpsError(
        "failed-precondition", "Publish a valid location before going online.",
      );
    }
  }
  // Location, tokens, and ride pointers remain untouched.
  await ref.update({ status });
  return { driverId, status };
}
