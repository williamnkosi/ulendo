import "../config/firebase";
import { getDatabase } from "firebase-admin/database";
import { https } from "firebase-functions/v1";
import {
  CompletedRide, DriverStatusEnum, RideData,
  RideCommandResponse, RideStatusEnum,
} from "../types/index";
import { saveTripHistory } from "./save_trip_history_helper";
import { endRide, offerExpired, RideState } from "./end_ride_helper";

export async function transitionRide(
  uid: string, rideId: string,
  expected: RideStatusEnum, next: RideStatusEnum,
  timestamp: "acceptedAt" | "arrivedAt" | "startedAt" | "completedAt",
): Promise<RideCommandResponse> {
  const db = getDatabase();
  if (next !== RideStatusEnum.COMPLETED) {
    let error: https.HttpsError | undefined;
    let expired = false;
    const result = await db.ref().transaction((current: RideState | null) => {
      error = undefined;
      expired = false;
      if (!current) return current;
      const ride = current.active_rides?.[rideId];
      if (!ride || ride.driverId !== uid) {
        error = new https.HttpsError("permission-denied",
          "Assigned driver only.");
        return;
      }
      if (ride.status !== expected ||
        current.drivers?.[uid]?.activeRideId !== rideId) {
        error = new https.HttpsError("failed-precondition",
          "Invalid ride status.");
        return;
      }
      const now = Date.now();
      if (expected === RideStatusEnum.OFFERED && offerExpired(ride, now)) {
        expired = true;
        return endRide(current, ride, RideStatusEnum.EXPIRED, now);
      }
      return { ...current,
        active_rides: { ...current.active_rides,
          [rideId]: { ...ride, status: next, [timestamp]: now } },
        drivers: { ...current.drivers, [uid]: { ...current.drivers?.[uid],
          status: DriverStatusEnum.BUSY } },
      };
    }, undefined, false);
    if (error) throw error;
    const confirmed = (result.snapshot.val() as RideState | null)
      ?.active_rides?.[rideId];
    if (!result.committed || expired || confirmed?.status !== next) {
      throw new https.HttpsError("failed-precondition", expired ?
        "This offer has expired." : "Ride is unavailable.");
    }
    return { rideId, status: next };
  }
  const snapshot = await db.ref(`active_rides/${rideId}`).get();
  if (!snapshot.exists()) {
    throw new https.HttpsError("not-found", "Ride not found.");
  }
  const ride = snapshot.val() as RideData;
  if (ride.driverId !== uid) {
    throw new https.HttpsError("permission-denied", "Assigned driver only.");
  }
  if (ride.status !== expected) {
    throw new https.HttpsError("failed-precondition", "Invalid ride status.");
  }
  const now = Date.now();
  if (ride.acceptedAt === undefined || ride.arrivedAt === undefined ||
    ride.startedAt === undefined) {
    throw new https.HttpsError("failed-precondition", "Missing trip times.");
  }
  const completed: CompletedRide = {
    ...ride, driverId: uid, status: RideStatusEnum.COMPLETED,
    acceptedAt: ride.acceptedAt, arrivedAt: ride.arrivedAt,
    startedAt: ride.startedAt, completedAt: now,
  };
  await saveTripHistory(completed);
  await db.ref().update({
    [`active_rides/${rideId}`]: null,
    [`riderState/${ride.riderId}/activeRideId`]: null,
    [`drivers/${uid}/activeRideId`]: null,
    [`drivers/${uid}/status`]: DriverStatusEnum.AVAILABLE,
  });
  return { rideId, status: next };
}
